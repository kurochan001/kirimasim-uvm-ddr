# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Check how the whole-controller experiment accounts for each contract."""

import contextlib
import io
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import ddr_contracts as contracts  # noqa: E402


class ContractsTest(unittest.TestCase):
    def setUp(self) -> None:
        self.kept = contracts.INITIAL + contracts.INPUTS
        self.data = dict(schema="kirimasim-formal/1", backend="native", depth=5, top="ddr_mc", status="BOUNDED_SAFE",
                         assumptions=list(self.kept), checked_assumptions=sorted(contracts.SCHEDULER),
                         properties=[dict(id=name, kind="assert", checked_samples=5, status="BOUNDED_SAFE", reason="bound_exhausted")
                                     for name in sorted(contracts.SCHEDULER)])

    def check(self) -> bool:
        with contextlib.redirect_stdout(io.StringIO()):
            return contracts.check_report(self.data, self.kept, 5)

    def test_only_a_complete_bound_counts(self) -> None:
        self.assertTrue(self.check())
        entry = self.data["properties"][0]
        entry["checked_samples"] = 4
        self.assertFalse(self.check())
        entry["checked_samples"] = 5
        for status in ("FAILED", "INCONCLUSIVE"):
            entry["status"] = status
            self.assertFalse(self.check())

    def test_no_hidden_or_lost_contracts(self) -> None:
        for key in ("assumptions", "checked_assumptions", "properties"):
            value = self.data[key].pop()
            with self.assertRaises(contracts.ToolError):
                self.check()
            self.data[key].append(value)
        self.data["skipped"] = self.data["checked_assumptions"][:1]
        with self.assertRaises(contracts.ToolError):
            self.check()


if __name__ == "__main__":
    unittest.main()
