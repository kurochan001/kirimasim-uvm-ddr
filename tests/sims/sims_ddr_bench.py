# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""The parts of the bench of ddr_mc by themselves.

`driver_c` runs the C driver of sw/ on the host, as C99, and compares each access with section 5.3 of the specification.
`ddr_scoreboard` plays the design to the scoreboard and to the performance monitor of tb/env, with one fault at a time. It
also wants each message of the scoreboard at least once, so a check without a fault for it does not go unseen.
`driver_mistakes` starts the DRAM in the whole bench, with the C driver and one mistake in each run (INIT-04). The checkers or the
model of the DRAM have to name the mistake, and nothing else.
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
from pathlib import Path
from typing import Callable

from harness import ROOT, NotRun, finished, simulate, uvm, verdict, wrong_parts
from sims_common import APB_FILES, AXI4_FILES, IRQ_FILES, MGR_FILES

import sim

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


def calls(path: str, name: str) -> list[list[str]]:
    """The strings in each call of a function, to the bracket that ends the call."""
    text, found = (ROOT / path).read_text(encoding="utf-8"), []
    for start in re.finditer(rf"\b{name}\((?!string)", text):
        depth, strings = 1, []
        for token in re.finditer(r'"([^"]*)"|[()]', text[start.end():]):
            depth += {"(": 1, ")": -1}.get(token[0], 0)
            if depth == 0:
                break
            if token[1] is not None:
                strings.append(token[1])
        found.append(strings)
    return found


def messages() -> list[tuple[str, str]]:
    """The ID of each message of the scoreboard and of the monitor, with the longest piece of its text that has no value in it."""
    wanted = [("PERF_CONDITIONS", text) for strings in calls("tb/env/ddr_mc_perf_monitor.svh", "condition") for text in strings]
    for name, first, *more in calls("tb/env/ddr_mc_scoreboard.svh", "problem"):
        # A longer text after the first one is a choice of the message, such as the two reasons that a PRECHARGE may lack
        wanted += [(name, text) for text in (first, *(text for text in more if len(text) > 12))]
    return [(name, max(re.split(r"%\d*\w", text), key=len).strip()) for name, text in wanted]


def ddr_scoreboard(work: Path) -> list[str]:
    code, log, result = simulate(work, "ddr_scoreboard", [*uvm(), *ENV_FILES, f"{BENCH}/tb_ddr_scoreboard.sv"])
    reported = [line for line in log.splitlines() if line.startswith("UVM_ERROR")]
    unseen = [f"no fault gives the message [{name}] ... {text}" for name, text in messages() if not any(f"[{name}]" in line and text in line for line in reported)]
    return [*wrong_parts(log), *unseen, *finished(code, result)]


# The names that the test t_driver_mistake knows. The last two are no mistakes in the end: software may write a mode register again
MISTAKES = ("without_mr5", "swapped", "without_zqcl", "zqcl_short", "wrong_cl", "reset_low", "cke_low", "txpr", "tmod", "enabled_early", "cke_falls",
            "command_before_cke", "again", "corrected")


def driver_mistakes(work: Path) -> list[str]:
    kirimasim, _ = sim.tools()
    builds, _ = sim.load()
    reasons = []
    with sim.ready(builds["ddr_mc"], False) as (directory, _, _):
        for number, name in enumerate(MISTAKES, 1):
            log = work / f"driver_mistakes_{number:02}_{name}.log"           # scripts/mutate.py looks for a number after the name
            result = log.with_suffix(".result.json")
            command = [str(kirimasim), f"--load-sir={directory / 'design.sir'}", "--uvm-dpi", "-sv_lib", str(directory / "libdpi"), "+UVM_TESTNAME=t_driver_mistake",
                       "+UVM_NO_RELNOTES", f"+MISTAKE={name}", "--seed=1", "--fail-on-error", "--max-time=1ms", f"--result={result}"]
            done = subprocess.run(command, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", timeout=300)
            log.write_text(done.stdout, encoding="utf-8")
            reasons += [f"{name}: {reason}" for reason in [*wrong_parts(done.stdout), *finished(done.returncode, verdict.read_result(result))]]
    return reasons


SIMS: dict[str, Callable[[Path], list[str]]] = {"driver_c": driver_c, "ddr_scoreboard": ddr_scoreboard, "driver_mistakes": driver_mistakes}
