# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""The parts of the bench of ddr_mc by themselves.

`driver_c` runs the C driver of sw/ on the host, as C99, and compares each access with section 5.3 of the specification.
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
from pathlib import Path
from typing import Callable

from harness import ROOT, NotRun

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


SIMS: dict[str, Callable[[Path], list[str]]] = {"driver_c": driver_c}
