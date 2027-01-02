# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""The sums that the registers can give, in the generator of the simulation mc_limit_covers."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "sims"))
import limit_covers  # noqa: E402


class SumsTest(unittest.TestCase):
    def test_the_sums_of_the_registers(self):
        pairs = {(cwl + 4 + short, cwl + 4 + long) for cwl in range(9, 21) for short in range(1, 16) for long in range(1, 16)}
        for short in range(14, 40):
            for long in range(14, 40):
                self.assertEqual(limit_covers.write_to_read_possible(short, long), (short, long) in pairs, (short, long))
        totals = {cwl + 4 + twr for cwl in range(9, 21) for twr in range(8, 32)}
        for total in range(21, 64):
            self.assertEqual(limit_covers.write_to_precharge_possible(total), total in totals, total)

    def test_each_line_is_whole(self):
        for lines, width in ((limit_covers.rank(5, 4), 17), (limit_covers.bank(5, 4), 14)):
            self.assertEqual({len(line.split()) for line in lines.text}, {width})
            self.assertEqual(sum(lines.wanted.values()), sum(line.split()[-1] != "0" for line in lines.text))
