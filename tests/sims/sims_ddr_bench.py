# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""The parts of the bench of ddr_mc by themselves.

`driver_c` runs the C driver of sw/ on the host, as C99, and compares each access with section 5.3 of the specification.
`ddr_scoreboard` plays the design to the scoreboard and to the performance monitor of tb/env, with one fault at a time. It
also wants each message of the scoreboard at least once, so a check without a fault for it does not go unseen.
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
from pathlib import Path
from typing import Callable

from harness import ROOT, NotRun, finished, simulate, uvm, wrong_parts
from sims_common import APB_FILES, AXI4_FILES, IRQ_FILES, MGR_FILES

BENCH = "tests/sims/bench"


def driver_c(work: Path) -> list[str]:
    compiler = shutil.which(os.environ.get("CC", "cc"))
    if not compiler:
        raise NotRun("no C compiler: set CC, or install one named cc")
    program = work / "driver_c"
    built = subprocess.run([compiler, "-std=c99", "-Wall", "-Wextra", "-Wpedantic", "-Werror", "-o", str(program), "sw/ddr_mc_driver.c", f"{BENCH}/driver_host.c"],
                           cwd=ROOT, capture_output=True, text=True, timeout=120)
    if built.returncode != 0:
        return [f"the driver is no C99: {built.stderr.strip()[:500]}"]
    done = subprocess.run([str(program)], capture_output=True, text=True, timeout=60)
    (work / "driver_c.log").write_text(done.stdout, encoding="utf-8")
    reasons = [line for line in done.stdout.splitlines() if line.startswith("error: ")][:5]
    if done.returncode != 0 or not re.search(r"^CHECKS [1-9]\d*$", done.stdout, re.MULTILINE):
        reasons.append(f"exit code {done.returncode}, or no count of checks")
    return reasons


# What the environment needs. The C driver is left out: the functions that it calls stay unresolved, and nobody calls them.
ENV_FILES = [*APB_FILES, *AXI4_FILES, *MGR_FILES, *IRQ_FILES, "tb/common/clk_rst_if.sv", "tb/ral/ddr_mc_reg_pkg.sv", "tb/ddr/ddr_pkg.sv", "tb/ddr/dfi_if.sv",
             "tb/env/ddr_mc_ports_pkg.sv", "tb/env/ddr_mc_probe.sv", "tb/sw/ddr_mc_sw_pkg.sv", "+incdir+tb/env", "tb/env/ddr_mc_env_pkg.sv"]


def messages() -> list[tuple[str, str]]:
    """The ID of each message of the scoreboard, with the longest piece of its text that has no value in it."""
    text = (ROOT / "tb/env/ddr_mc_scoreboard.svh").read_text(encoding="utf-8")
    found = []
    for call in re.finditer(r'problem\("(SCB_\w+)", (.*)', text):
        strings = re.findall(r'"([^"]*)"', call[2]) or re.findall(r'"([^"]*)"', text[call.start() + 10:call.start() + 400])
        found.append((call[1], max(re.split(r"%\d*\w", strings[0]), key=len).strip()))
    return found


def ddr_scoreboard(work: Path) -> list[str]:
    code, log, result = simulate(work, "ddr_scoreboard", [*uvm(), *ENV_FILES, f"{BENCH}/tb_ddr_scoreboard.sv"])
    reported = [line for line in log.splitlines() if line.startswith("UVM_ERROR")]
    unseen = [f"no fault gives the message [{name}] ... {text}" for name, text in messages() if not any(f"[{name}]" in line and text in line for line in reported)]
    return [*wrong_parts(log), *unseen, *finished(code, result)]


SIMS: dict[str, Callable[[Path], list[str]]] = {"driver_c": driver_c, "ddr_scoreboard": ddr_scoreboard}
