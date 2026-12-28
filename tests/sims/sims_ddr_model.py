# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""The simulations of the models of the PHY and of the DRAM.

`ddr_dram` drives the pins of the model of the DRAM with legal commands, and `ddr_dram_2400` does so with the other clock.
`ddr_dram_reports` makes one mistake after the other and sees that the model names each of them. It also takes the DRAM off the pins.
Its second run has the other clock, which begins after 9000 s, when a real number of ns takes two times for one.

`ddr_phy` has both models behind the PHY interface: all pairs of CL and CWL, every delay of the PHY, and resets at any time.
`ddr_phy_2400` does so with the clock of the faster device, and once more with a clock that four periods of CK do not divide.
`ddr_phy_reports` plays a controller with mistakes, at all three clocks. With a latency that is wrong by one clock no line may be right.
Two of its four runs begin with a rising edge at time 0, and one has a clock that begins after 4500 s, when a real number of ns no longer
tells one ps from the next.
"""

from __future__ import annotations

import re
from pathlib import Path
from typing import Callable

from harness import PART, finished, simulate

DDR = "tb/ddr"
TESTS = "tests/sims/ddr"
BOTH = [f"{DDR}/ddr_pkg.sv", f"{DDR}/ddr4_if.sv", f"{DDR}/dfi_if.sv", f"{DDR}/ddr_phy.sv", f"{DDR}/ddr_dram.sv", f"{TESTS}/tb_ddr_phy.sv"]
DRAM = [f"{DDR}/ddr_pkg.sv", f"{DDR}/ddr4_if.sv", f"{DDR}/ddr_dram.sv", f"{TESTS}/tb_ddr_dram.sv"]
REPORT = re.compile(r": (?:error|fatal): (?:((?:DRAM|PHY)_[A-Z]+): )?(.*)")


def legal(work: Path, name: str, arguments: list[str]) -> list[str]:
    """A run in which nothing may be reported."""
    code, log, result = simulate(work, name, arguments)
    reasons = [line.strip() for line in log.splitlines() if REPORT.search(line)][:5]
    return reasons + ([f"exit code {code}"] if code else []) + finished(code, result) + counted_checks(log)


def counted_checks(log: str) -> list[str]:
    return [] if re.search(r"^CHECKS [1-9]\d*$", log, re.MULTILINE) else ["the log has no count of checks"]


def announced(work: Path, name: str, arguments: list[str], parts: int, limit: str = "1ms") -> list[str]:
    """A run whose lines "PART <name>: <labels>" say which reports of the models come until the next one. No other report may
    come, and each label has to. The bench reports with TB, which is never expected."""
    code, log, result = simulate(work, name, arguments, limit)
    found: list[tuple[str, set[str], set[str]]] = [("the start", set(), set())]
    for line in log.splitlines():
        if part := PART.match(line):
            found.append((part[1], set(part[2].split()), set()))
        elif report := REPORT.search(line):
            found[-1][2].add(report[1] or report[2])
    reasons = [f"{part}: expected {', '.join(sorted(want)) or 'nothing'}, reported {', '.join(sorted(got)) or 'nothing'}"
               for part, want, got in found if want != got]
    if len(found) - 1 < parts:
        reasons.append(f"{len(found) - 1} parts in the place of {parts}")
    return reasons[:8] + finished(code, result) + counted_checks(log)


# Where a simulation has several runs, the names of the later ones go on with a digit: scripts/mutate.py reads no other log beside the first one
def ddr_dram(work: Path) -> list[str]:
    return legal(work, "ddr_dram", [*DRAM, "--seed=1"])


def ddr_dram_2400(work: Path) -> list[str]:
    return legal(work, "ddr_dram_2400", [*DRAM, "-GTCK=833", "--seed=2"])


def ddr_dram_reports(work: Path) -> list[str]:
    return (announced(work, "ddr_dram_reports", [*DRAM, "-GFAULTS=1", "--seed=1"], 107)
            + announced(work, "ddr_dram_reports_2400_late", [*DRAM, "-GFAULTS=1", "-GTCK=833", "-GSTART=9000", "--seed=2"], 107, "9001s"))


def ddr_phy(work: Path) -> list[str]:
    return legal(work, "ddr_phy", [*BOTH, "--seed=1"])


def ddr_phy_2400(work: Path) -> list[str]:
    return (legal(work, "ddr_phy_2400", [*BOTH, "-GPERIOD=3332", "--seed=2"])
            + legal(work, "ddr_phy_3333", [*BOTH, "-GPERIOD=3333", "-GPAIRS=20", "-GRESETS=20", "--seed=3"]))


def ddr_phy_reports(work: Path) -> list[str]:
    return (announced(work, "ddr_phy_reports", [*BOTH, "-GFAULTS=1", "-GAT_ONCE=1", "--seed=1"], 124)
            + announced(work, "ddr_phy_reports_2400", [*BOTH, "-GFAULTS=1", "-GPERIOD=3332", "--seed=2"], 124)
            + announced(work, "ddr_phy_reports_3333", [*BOTH, "-GFAULTS=1", "-GPERIOD=3333", "-GAT_ONCE=1", "--seed=3"], 124)
            + announced(work, "ddr_phy_reports_3333_late", [*BOTH, "-GFAULTS=1", "-GPERIOD=3333", "-GSTART=4500000", "--seed=4"], 124, "4501s"))


SIMS: dict[str, Callable[[Path], list[str]]] = {
    "ddr_dram": ddr_dram, "ddr_dram_2400": ddr_dram_2400, "ddr_dram_reports": ddr_dram_reports,
    "ddr_phy": ddr_phy, "ddr_phy_2400": ddr_phy_2400, "ddr_phy_reports": ddr_phy_reports,
}
