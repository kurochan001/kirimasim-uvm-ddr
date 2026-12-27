# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Check section 5.3 against the Samsung sources in docs/notes/d1-sources.md."""

import json
import tomllib
import unittest
from fractions import Fraction
from math import ceil
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PERIOD_PS = {"DDR4-1600": 1250, "DDR4-2400": 833}


def timings(period_ps):
    """One x16 device, 2 KiB pages, fixed BL8 and 1x refresh up to 85 C."""
    def clocks(ps, minimum=0):
        # [1] 14.5. At 833 ps, 7500 ps needs 9 clocks but 350000 ps needs 421.
        return max(minimum, ceil(Fraction(ps, period_ps) - Fraction(1, 40)))

    # Speed bins of [1], Tables 31 and 34. All times below are in ps.
    slow = period_ps == 1250
    cl, cwl = (11, 9) if slow else (17, 12)
    rp = 13750 if slow else 14160
    ras = 35000 if slow else 32000
    rfc = 350000
    # [1] Tables 52 and 53. Only TREFI counts whole controller cycles.
    return {
        "TXPR": clocks(rfc + 10000, 5),
        "TMRD": 8,
        "TMOD": clocks(15000, 24),
        "TZQINIT": 1024,
        "TDLLK": 597 if slow else 768,
        "TIM0.TRCD": clocks(rp),
        "TIM0.TRP": clocks(rp),
        "TIM0.TRAS": clocks(ras),
        "TIM0.TRTP": clocks(7500, 4),
        "TIM1.TRC": clocks(ras + rp),
        "TIM1.TWR": clocks(15000),
        "TIM1.TRFC": clocks(rfc),
        "TIM2.TRRD_S": clocks(6000 if slow else 5300, 4),
        "TIM2.TRRD_L": clocks(7500 if slow else 6400, 4),
        "TIM2.TFAW": clocks(35000 if slow else 30000, 28),
        "TIM2.TCCD_L": clocks(6250 if slow else 5000, 5),
        "TIM3.TWTR_S": clocks(2500, 2),
        "TIM3.TWTR_L": clocks(7500, 4),
        "TIM3.TRTW": cl - cwl + 8 // 2 + 1 + 1,  # [2] Table 61, one-clock preamble
        "LAT.CL": cl,
        "LAT.CWL": cwl,
        "REFRESH.TREFI": 7800000 // (4 * period_ps),
    }


def mode_registers(fields):
    """Encode the two profiles using [2] section 1.5. MR0 A12 and A13 stay low."""
    cl_6_4, cl_2 = {11: (1, 0), 17: (6, 1)}[fields["LAT.CL"]]
    wr_rtp = {(12, 6): 1, (18, 9): 4}[fields["TIM1.TWR"], fields["TIM0.TRTP"]]
    return {
        "MR0": (wr_rtp << 9) | (1 << 8) | (cl_6_4 << 4) | (cl_2 << 2),  # DLL reset
        "MR1": 1,  # DLL enabled
        "MR2": (fields["LAT.CWL"] - 9) << 3,
        "MR3": 0,  # Fixed 1x refresh
        "MR4": 0,  # One-clock preambles
        "MR5": 1 << 10,  # Data mask enabled
        "MR6": (fields["TIM2.TCCD_L"] - 4) << 10,
    }


class DdrSpecTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        spec = json.loads((ROOT / "vplan/spec.json").read_text(encoding="utf-8"))
        cls.rows = [row for row in spec["items"] if row["section"] == "5.3" and row["kind"] == "row"]

    def column(self, speed, *tables):
        values = {}
        for row in self.rows:
            if row["header"][0] in tables:
                name = row["cells"][0]
                self.assertNotIn(name, values)
                values[name] = int(row["cells"][row["header"].index(speed)], 0)
        return values

    def test_waits_and_fields(self):
        for speed, period in PERIOD_PS.items():
            with self.subTest(speed=speed):
                self.assertEqual(self.column(speed, "Wait", "Field"), timings(period))

    def test_mode_registers(self):
        for speed, period in PERIOD_PS.items():
            with self.subTest(speed=speed):
                self.assertEqual(self.column(speed, "Mode register"), mode_registers(timings(period)))

    def test_reset_values(self):
        with (ROOT / "rtl/regs/ddr_mc_regs.toml").open("rb") as source:
            registers = tomllib.load(source)["register"]
        resets = {reg["name"] + "." + field["name"]: field.get("reset")
                  for reg in registers for field in reg["field"]}
        for name, value in self.column("DDR4-1600", "Field").items():
            with self.subTest(field=name):
                self.assertEqual(resets[name], value)


if __name__ == "__main__":
    unittest.main()
