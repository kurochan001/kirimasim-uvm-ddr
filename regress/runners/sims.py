# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""The runner for an item that rests on simulations of tests/sims, such as the self-test of a model.

    python3 regress/runners/sims.py --sim ddr_phy ddr_phy_2400 --out work/one

Each simulation judges itself, as in `python3 tests/sims/run.py --only`. This script adds the junit.xml for kirimasim-regress.
Exit codes: 0 passed, 1 failed, 2 the command line is wrong, 3 a tool is missing.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path
from typing import Sequence

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "scripts"), str(ROOT / "tests/sims")]

import junit  # noqa: E402
import run  # noqa: E402


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="sims.py", description="Run simulations of tests/sims for an item.")
    parser.add_argument("--sim", nargs="+", required=True, choices=list(run.SIMS), metavar="NAME", help="the names of the simulations")
    parser.add_argument("--out", type=Path, required=True, help="the directory for the logs and the results")
    options = parser.parse_args(argv)
    out = options.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    cases: dict[str, list[str]] = {}
    for name in dict.fromkeys(options.sim):
        state, cases[name] = run.perform(name, out)
        if state == 3:
            print(f"sims.py: not run: {'; '.join(cases[name])}", file=sys.stderr)
            return 3
        print("\n  ".join([f"{'FAIL' if state else 'pass'}  {name}", *cases[name]]))
    junit.write_cases(out, "sims", cases)
    return 1 if any(cases.values()) else 0


if __name__ == "__main__":
    sys.exit(main())
