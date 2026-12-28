# Copyright (c) 2026 The kirimasim-uvm-template Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""What the simulations of tests/sims share: how one is started, and how its log is judged.

A file sims_<name>.py beside this one holds simulations. Its dictionary SIMS gives each a name and a
function that takes the directory for the logs and returns the reasons for a failure, none for a pass.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
import tomllib
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(ROOT / "scripts"))

import detection  # noqa: E402
import toolchain  # noqa: E402
import verdict  # noqa: E402

PART = verdict.PART


class NotRun(Exception):
    """A tool is missing."""


def simulate(work: Path, name: str, arguments: list[str], limit: str = "1ms") -> tuple[int, str, Any]:
    """`limit` is the time in the simulation at which a run that has not ended is stopped."""
    kirimasim = toolchain.find_kirimasim()
    if kirimasim is None:
        raise NotRun("kirimasim is not found")
    result = work / f"{name}.result.json"
    command = [str(kirimasim), "--timescale=1ns/1ps", "--top=tb", *arguments, "--fail-on-error", f"--max-time={limit}", f"--result={result}"]
    done = subprocess.run(command, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", timeout=300)
    (work / f"{name}.log").write_text(done.stdout, encoding="utf-8")
    return done.returncode, done.stdout, verdict.read_result(result)


def nothing_more_to_learn(work: Path, name: str, seed: str = "") -> bool:
    """scripts/mutate.py waits for the report SIMS_STOP_AT of a planted bug, and the run has given it. The later runs of the same
    simulation cannot change the answer then."""
    wanted = os.environ.get("SIMS_STOP_AT")
    if not wanted:
        return False
    found = detection.of_run((work / f"{name}.log").read_text(encoding="utf-8"), verdict.read_result(work / f"{name}.result.json"), ROOT, seed)
    return any(detection.names(wanted, report) for report in found)


def sources(block: str) -> list[str]:
    """The files of a block, from the block list."""
    with open(ROOT / "docs/strategy/blocks.toml", "rb") as file:
        return next(entry["sources"] for entry in tomllib.load(file)["block"] if entry["name"] == block)


def counted(work: Path, name: str, arguments: list[str], **more: str) -> list[str]:
    """Run a testbench that calls $error for each fault and ends with a line CHECKS <number>. `more` goes on to simulate()."""
    code, log, result = simulate(work, name, arguments, **more)
    reasons = [line.strip() for line in log.splitlines() if re.search(r"\b(?:error|fatal): ", line)][:5]
    if code != 0 or not isinstance(result, dict) or result.get("end", {}).get("reason") != "finish":
        reasons.append(f"exit code {code}, without a normal end")
    checks = re.findall(r"^CHECKS (\d+)$", log, re.MULTILINE)
    if len(checks) != 1 or int(checks[0]) == 0:
        reasons.append("the log has no count of checks")
    return reasons


def wrong_parts(log: str) -> list[str]:
    """Compare what each part of a test reported with what its line "PART <name>: <labels>" announces.

    The labels are those of assertions and the IDs of UVM errors. An error before the first part, and one
    without a label, is never expected.
    """
    seen = verdict.part_faults(log)
    if seen is None:
        return ["the log has no part"]
    reasons: dict[tuple[str, str, str], str] = {}
    for fault in seen:     # of each label only the first message
        reasons.setdefault((fault.part, fault.kind, fault.label), str(fault))
    return list(reasons.values())


def finished(code: int, result: Any) -> list[str]:
    """A test that breaks rules ends with the exit code 1, because the errors are reported."""
    if code in (0, 1) and isinstance(result, dict) and result.get("end", {}).get("reason") == "finish":
        return []
    return [f"exit code {code}, without a normal end"]


def uvm() -> list[str]:
    home = toolchain.find_uvm(toolchain.load_lock())
    if home is None:
        raise NotRun("UVM is not found: run dv.py fetch-uvm")
    return [f"+incdir+{home / 'src'}", "--uvm-dpi", str(home / "src" / "uvm_pkg.sv"), "+UVM_NO_RELNOTES"]
