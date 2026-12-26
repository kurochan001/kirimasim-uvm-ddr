# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""The simulations of this project.

`regs_limits` checks the generated register block without UVM. Those that start with `d0_` are the trials of step D0
(docs/notes/d0-trials.md), in a short form.
"""

from __future__ import annotations

import re
from pathlib import Path
from typing import Callable

import gen_regs
from harness import ROOT, counted, simulate

TRIALS = "docs/notes/d0-trials"
PINS = [f"{TRIALS}/{name}.sv" for name in ("trial_pkg", "trial_source", "trial_phy", "trial_dram", "trial_rules", "tb_pins")]
REFUSED = "unsupported: a multiply clocked property (not implemented yet)"


def regs_limits(work: Path) -> list[str]:
    """The generated register block alone. Its vectors come from the register description: each field at and beside its limits."""
    block = gen_regs.read_description((ROOT / "rtl/regs/ddr_mc_regs.toml").read_text(encoding="utf-8"))
    lines = []
    for register in block.registers:
        fields = [field for field in register.fields if field.access == "RW"]
        if not fields or register.name == "CTRL":  # the testbench writes CTRL itself
            continue
        free = all(field.writable is None for field in fields)
        rows = [(register.reset, True)]
        for field in fields:
            top = 2 ** field.width - 1
            low, high = field.minimum or 0, top if field.maximum is None else field.maximum
            others = register.reset & ~(top << field.lsb)
            rows += [(others | value << field.lsb, low <= value <= high) for value in sorted({low - 1, low, high, high + 1}) if 0 <= value <= top]
        lines += [f"    '{{12'h{register.offset:03x}, 32'h{data:08x}, 1'b{legal:d}, 1'b{free:d}, 32'h{data:08x}}}" for data, legal in rows]
    vectors = work / "regs_limits.svh"
    vectors.write_text(",\n".join(lines) + "\n", encoding="utf-8")
    return counted(work, "regs_limits", [f'-DVECTORS="{vectors}"', "rtl/regs/ddr_mc_regs.sv", "tests/sims/regs/tb_regs.sv"])


def d0_pins(work: Path) -> list[str]:
    """Trial 1: a real pattern of commands at the pins, with the limits of two speeds, and once without pins."""
    reasons = []
    for table, pins in ((1600, 1), (2400, 1), (2400, 0)):
        found = counted(work, f"d0_pins_{table}_{pins}", [*PINS, f"-DTABLE={table}", f"-DPINS={pins}", "--seed=1"])
        reasons += [f"DDR4-{table}, {'with' if pins else 'without'} pins: {reason}" for reason in found]
    return reasons


def d0_pages(work: Path) -> list[str]:
    """Trial 2: each way to hold the content of the DRAM gives back what was written."""
    return [f"form {form}: {reason}" for form in range(6)
            for reason in counted(work, f"d0_pages_{form}", [f"{TRIALS}/pages.sv", f"-DFORM={form}", "-DWORDS=20000", "-DSPREAD=64"])]


def d0_two_clocks(work: Path) -> list[str]:
    """Trial 3: assertions from CK to DQS, and two planted bugs that they have to name.

    The releases of kirimasim up to 0.7.3 refuse two clocks. That is their expected result, a known gap and no pass of the trial.
    """
    code, log, _ = simulate(work, "d0_two_clocks", [*PINS, "-DTWO_CLOCKS", "--seed=1"])
    if REFUSED in log:
        return [] if code == 2 else [f"two clocks are refused with the exit code {code}, not 2"]
    reasons = counted(work, "d0_two_clocks", [*PINS, "-DTWO_CLOCKS", "--seed=1"])
    for plant, label in ((1, "ap_read_strobe"), (2, "ap_write_strobe")):
        _, log, _ = simulate(work, f"d0_two_clocks_plant_{plant}", [*PINS, "-DTWO_CLOCKS", f"-DPLANT={plant}", "--seed=1"])
        named = set(re.findall(r"error: (ap_\w+):", log))
        if named != {label}:
            reasons.append(f"planted bug {plant}: {', '.join(sorted(named)) or 'no assertion'} reports it, not {label} alone")
    return reasons


def d0_gaps(work: Path) -> list[str]:
    """The three gaps of the record. One that has gone is reported too, so that the record can change."""
    reasons = []
    for name, wanted, message in (
            ("gap_strobe_clock", 3, "a strength net operand must be read-only"),
            ("gap_property_delay", 2, "cannot reference local variable 'due'"),
            ("gap_page_array", 2, "unsupported: type 'logic[15:0]$[0:1023]'")):
        code, log, _ = simulate(work, f"d0_{name}", [f"{TRIALS}/{name}.sv"])
        if code != wanted or message not in log:
            reasons.append(f"{name}: expected the exit code {wanted} and {message!r}, got the exit code {code}")
    return reasons


SIMS: dict[str, Callable[[Path], list[str]]] = {
    "regs_limits": regs_limits, "d0_pins": d0_pins, "d0_pages": d0_pages, "d0_two_clocks": d0_two_clocks, "d0_gaps": d0_gaps}
