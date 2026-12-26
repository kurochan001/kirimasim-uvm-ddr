# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""The simulations of this project. `regs_limits` checks the generated register block without UVM."""

from __future__ import annotations

from pathlib import Path
from typing import Callable

import gen_regs
from harness import ROOT, counted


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


SIMS: dict[str, Callable[[Path], list[str]]] = {"regs_limits": regs_limits}
