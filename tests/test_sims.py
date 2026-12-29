# Copyright (c) 2026 The kirimasim-uvm-template Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Unit tests of tests/sims: how harness.py reads the log of a test that breaks rules on purpose, and how run.py finds the simulations."""

import contextlib
import importlib.util
import io
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock
from xml.etree import ElementTree

sys.path.insert(0, str(Path(__file__).resolve().parent / "sims"))

import harness  # noqa: E402
import run  # noqa: E402
import sims_ddr_mc  # noqa: E402

LOG = """\
UVM_INFO @ 0: reporter [RNTST] Running test t_bus...
PART legal: 
PART hold: ap_hold BUS_X
tb/bus_if.sv:7: error: ap_hold: the address changed [tb.v @ 35000ps]
tb/bus_if.sv:7: error: ap_hold: the address changed [tb.v @ 45000ps]
UVM_ERROR tb/bus.svh(5) @ 45000: uvm_test_top.agent [BUS_X] X on the bus
PART end:
UVM_ERROR :    1
"""


class WrongParts(unittest.TestCase):
    def test_each_part_reports_what_it_announces(self):
        self.assertEqual(harness.wrong_parts(LOG), [])

    def test_a_label_that_is_missing_or_not_announced(self):
        self.assertEqual(harness.wrong_parts(LOG.replace("ap_hold BUS_X", "ap_hold ap_known")), ["hold: unexpected BUS_X: X on the bus", "hold: missing ap_known"])
        self.assertEqual(harness.wrong_parts(LOG.replace("PART hold: ap_hold BUS_X\n", "")), 
                         ["legal: unexpected ap_hold: the address changed [tb.v @ 35000ps]", "legal: unexpected BUS_X: X on the bus"])

    def test_an_error_after_its_part_belongs_to_the_next_one(self):
        moved = LOG.replace("PART end:\n", "").replace("PART legal: \n", "PART legal: \nPART empty: ap_hold\n")
        self.assertEqual(harness.wrong_parts(moved), ["empty: missing ap_hold"])

    def test_an_error_without_a_label_or_before_the_first_part(self):
        self.assertEqual(harness.wrong_parts(LOG + "tb.sv:9: error: null class handle access [tb @ 5ps]\n"), ["end: unexpected null class handle access [tb @ 5ps]"])
        self.assertEqual(harness.wrong_parts("UVM_FATAL tb.sv(3) @ 0: t [CFG] no cfg\n" + LOG), ["the start: unexpected CFG: no cfg"])

    def test_the_reports_of_a_model(self):
        """They have a name in capitals before a colon, and perhaps a place before the name."""
        log = "PART late: PHY_LATE phy/TRCD\ntb.sv:3: error: PHY_LATE: phy_a changed [tb @ 5ps]\ntb.sv:4: error: phy/TRCD: 3 slots [tb @ 5ps]\n"
        self.assertEqual(harness.wrong_parts(log), [])
        self.assertEqual(harness.wrong_parts(log.replace("PHY_LATE phy/", "")),
                         ["late: unexpected PHY_LATE: phy_a changed [tb @ 5ps]", "late: unexpected phy/TRCD: 3 slots [tb @ 5ps]", "late: missing TRCD"])
        self.assertEqual(harness.wrong_parts(log.replace("late: PHY", "late: PINS_X PHY")), ["late: missing PINS_X"])

    def test_a_log_without_parts(self):
        self.assertEqual(harness.wrong_parts("CHECKS 5\n"), ["the log has no part"])

    def test_a_planted_bug_needs_no_run_after_the_one_that_finds_it(self):
        """The runs end early by the rule that judges the bug: a report of a simulation, wherever it stands in the log."""
        noise = "a.sv:1: error: OTHER: no [tb @ 1ps]\n" * 9
        logs = [("", "simulation"), ("a.sv:2: error: LIMIT: 3 slots [tb @ 1ps]\n", "elaboration"), (f"{noise}a.sv:2: error: LIMIT: 3 slots [tb @ 1ps]\n", "simulation"), ("", "simulation")]
        for stop_at, runs in (("LIMIT:", 3), ("", 4), ("NOTHING:", 4), ("--seed=2", 4), ("exit code 1", 4)):
            with self.subTest(stop_at=stop_at), tempfile.TemporaryDirectory() as directory, mock.patch.dict(os.environ, {"SIMS_STOP_AT": stop_at}):
                work = Path(directory)

                def simulate(_, name, arguments):
                    log, stage = logs[int(arguments[-1][-1]) - 1]
                    (work / f"{name}.log").write_text(log)
                    (work / f"{name}.result.json").write_text(f'{{"stage": "{stage}"}}')
                    return 1, log, {"stage": stage}
                with mock.patch.object(harness, "simulate", side_effect=simulate) as simulated:
                    sims_ddr_mc._design("one", *(f"--seed={seed}" for seed in range(1, 5)))(work)
                self.assertEqual(simulated.call_count, runs)

    def test_only_a_normal_end_counts(self):
        finish, limit = {"end": {"reason": "finish"}}, {"end": {"reason": "time_limit"}}
        self.assertEqual(harness.finished(0, finish) + harness.finished(1, finish), [])
        self.assertTrue(harness.finished(4, limit) and harness.finished(0, limit) and harness.finished(2, None))


class FindTest(unittest.TestCase):
    def test_the_simulations_of_every_file(self):
        self.assertLessEqual({"sync_fifo", "gaps", "apb", "apb_rules", "axi4_mem", "axi4_mgr", "axi4_rules", "irq"}, set(run.SIMS))

    def test_a_design_adds_a_file_and_no_name_twice(self):
        with tempfile.TemporaryDirectory() as work, mock.patch.object(sys, "path", [work, *sys.path]):
            for name, sims in (("sims_toy_a", "{'toy': print}"), ("sims_toy_b", "{'other': print}")):
                (Path(work) / f"{name}.py").write_text(f"SIMS = {sims}\n")
            self.assertEqual(list(run.simulations(Path(work))), ["toy", "other"])
            (Path(work) / "sims_toy_c.py").write_text("SIMS = {'toy': print}\n")
            with self.assertRaisesRegex(SystemExit, "sims_toy_c.py: another file has a simulation toy"):
                run.simulations(Path(work))


class RunnerTest(unittest.TestCase):
    """regress/runners/sims.py, which gives an item of the table a simulation of tests/sims."""

    def setUp(self):
        spec = importlib.util.spec_from_file_location("sims_runner", harness.ROOT / "regress/runners/sims.py")
        self.runner = importlib.util.module_from_spec(spec)
        path = list(sys.path)
        self.addCleanup(lambda: sys.path.__setitem__(slice(None), path))
        spec.loader.exec_module(self.runner)
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.out = Path(directory.name) / "out"

    def run_it(self, *names):
        def no_tool(work):
            raise harness.NotRun("kirimasim is not found")
        offered = {"good": lambda work: [], "bad": lambda work: ["late", "and wrong"], "no_tool": no_tool}
        with mock.patch.object(run, "SIMS", offered), contextlib.redirect_stdout(io.StringIO()) as said, contextlib.redirect_stderr(said):
            return self.runner.main(["--sim", *names, "--out", str(self.out)]), said.getvalue()

    def test_the_exit_code_and_the_cases(self):
        self.assertEqual(self.run_it("good"), (0, "pass  good\n"))
        self.assertEqual(self.run_it("good", "bad"), (1, "pass  good\nFAIL  bad\n  late\n  and wrong\n"))
        suite = ElementTree.parse(self.out / "junit.xml").getroot()
        self.assertEqual((suite.get("tests"), suite.get("failures"), [case.get("name") for case in suite]), ("2", "1", ["good", "bad"]))

    def test_a_missing_tool_is_no_result(self):
        code, said = self.run_it("good", "no_tool")
        self.assertEqual((code, "not run: kirimasim is not found" in said, (self.out / "junit.xml").exists()), (3, True, False))

    def test_an_unknown_name(self):
        with self.assertRaises(SystemExit) as stopped:
            self.run_it("none")
        self.assertEqual(stopped.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
