# Copyright (c) 2026 The kirimasim-uvm-template Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""The mutants: each patch says what it breaks, and a report is traced to the label of its property."""

import contextlib
import io
import json
import shutil
import re
import subprocess
import sys
import tempfile
import tomllib
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(ROOT / "scripts"), str(ROOT / "tests/sims")]

import mutate  # noqa: E402
import run  # noqa: E402

HEAD = "What: a bug\nBlock: b\nCheck: blocks\nExpects: ap_x\n"


class MutantsTest(unittest.TestCase):
    def test_every_mutant_changes_its_block_and_has_a_check(self):
        blocks = tomllib.loads((ROOT / "docs/strategy/blocks.toml").read_text(encoding="utf-8"))["block"]
        files = {block["name"]: block["sources"][-1] for block in blocks}
        for path in sorted((ROOT / "mutants").glob("*.patch")):
            mutant = mutate.read_mutant(path)
            with self.subTest(mutant=mutant.name):
                changed = re.findall(r"^\+\+\+ b/(\S+)$", path.read_text(encoding="utf-8"), re.MULTILINE)
                if (ROOT / mutant.block).is_dir():
                    self.assertEqual([str(Path(name).parent) for name in changed], [mutant.block])
                else:
                    # A model or a checker of tb/ddr/ is no block of the design. Its file has its name
                    self.assertEqual(changed, [files.get(mutant.block, f"tb/ddr/{mutant.block}.sv")])
                if mutate.ITEM.fullmatch(mutant.check):
                    table = tomllib.loads(mutate.items.find_workbook(ROOT / "vplan").with_suffix(".toml").read_text(encoding="utf-8"))
                    self.assertTrue([item for item in table["item"] if item["id"] == mutant.check and item.get("test")])
                else:
                    self.assertIn(mutant.check, run.SIMS)

    def test_every_mutant_fits_line_by_line(self):
        for path in sorted((ROOT / "mutants").glob("*.patch")):
            with self.subTest(mutant=path.stem), tempfile.TemporaryDirectory() as directory:
                for name in re.findall(r"^\+\+\+ b/(\S+)$", path.read_text(encoding="utf-8"), re.MULTILINE):
                    (Path(directory) / name).parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy(ROOT / name, Path(directory) / name)
                self.assertEqual(mutate.apply(path, Path(directory)), "")

    def test_a_patch_whose_surroundings_have_changed(self):
        change = "--- a/x.sv\n+++ b/x.sv\n@@ -1,5 +1,5 @@\n one\n two\n-three\n+bug\n four\n five\n"
        for text, fits in (("one\ntwo\nthree\nfour\nfive\n", True), ("zero\none\ntwo\nthree\nfour\nfive\n", True),
                           ("other\ntwo\nthree\nfour\nfive\n", False), ("one\ntwo\nthree\nfour\nother\n", False)):
            with self.subTest(text=text), tempfile.TemporaryDirectory() as directory:
                (Path(directory) / "x.sv").write_text(text, encoding="utf-8")
                (Path(directory) / "x.patch").write_text(HEAD + change, encoding="utf-8")
                reason = mutate.apply(Path(directory) / "x.patch", Path(directory))
                self.assertEqual("bug" in (Path(directory) / "x.sv").read_text(encoding="utf-8"), fits)
                (self.assertEqual if fits else self.assertNotEqual)(reason, "")

    def test_the_parts_have_each_mutant_once(self):
        chosen = [mutate.Mutant(f"m{number}", Path("x.patch"), "a bug", "b", f"check{number % 3}", "ap_x") for number in range(17)]
        for count in (1, 2, 3):
            parts = [mutate.part_of(chosen, mutate.part(f"{number}/{count}")) for number in range(1, count + 1)]
            self.assertEqual(sorted(mutant.name for one in parts for mutant in one), sorted(mutant.name for mutant in chosen))
            for check in ("check0", "check1", "check2"):    # each check is shared
                shares = [sum(mutant.check == check for mutant in one) for one in parts]
                self.assertLessEqual(max(shares) - min(shares), 1)
        for text in ("0/2", "3/2", "1", "1/0", "a/b", "1/2/3", ""):
            with self.subTest(text), self.assertRaises(mutate.argparse.ArgumentTypeError):
                mutate.part(text)

    def test_ci_runs_every_part(self):
        workflow = ROOT / ".github/workflows/ci.yml"
        if not workflow.is_file():
            self.skipTest("there is no workflow for the checks")
        text = workflow.read_text(encoding="utf-8")
        matrix = re.search(r"^ +part: \[(.*?)\]", text, re.MULTILINE)[1].split(", ")
        count = int(re.search(r'--only mutants --part "\$\{PART#mutants-\}/([0-9]+)"', text)[1])
        self.assertEqual(matrix, ["checks", *(f"mutants-{number}" for number in range(1, count + 1))])

    def test_a_repository_without_mutants(self):
        with tempfile.TemporaryDirectory() as name, mock.patch.object(mutate, "ROOT", Path(name)), contextlib.redirect_stdout(io.StringIO()) as said:
            self.assertEqual(mutate.main(["--out", str(Path(name) / "out")]), 4)
        self.assertEqual(said.getvalue(), "nothing to check: mutants/*.patch\n")

    def test_a_directory_that_a_project_does_not_have(self):
        with tempfile.TemporaryDirectory() as name:
            root, target = Path(name) / "root", Path(name) / "copy"
            (root / "rtl").mkdir(parents=True)
            (root / "rtl/a.sv").write_text("module a; endmodule\n")
            target.mkdir()
            with mock.patch.object(mutate, "ROOT", root):
                mutate.copy_design(target)
            self.assertEqual([path.relative_to(target).as_posix() for path in target.rglob("*")], ["rtl", "rtl/a.sv"])

    def test_wrong_heads(self):
        with tempfile.TemporaryDirectory() as name:
            path = Path(name) / "m.patch"
            path.write_text(HEAD + "--- a/x\n+++ b/x\n")
            self.assertEqual(mutate.read_mutant(path).expects, "ap_x")
            for text in (HEAD.replace("Expects: ap_x\n", ""), HEAD + "Other: 1\n", HEAD + "What: again\n", HEAD.replace("a bug", " ")):
                path.write_text(text + "--- a/x\n+++ b/x\n")
                with self.subTest(text=text), self.assertRaises(mutate.MutantError):
                    mutate.read_mutant(path)

    def test_the_check_of_an_item(self):
        """kirimasim-regress judges it, and only what it calls a failure or an error is a report."""
        passed = {"test": "t_a", "class": "pass", "reason": "", "first_error": None}
        slow = {"test": "t_b", "class": "fail", "reason": "measurement limits", "first_error": "copy: 900 cycles is outside its limits"}
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            (root / "vplan").mkdir()
            (root / "vplan/x_items.xlsx").write_bytes(b"")

            def regress(arguments, limit):
                out = Path(arguments[arguments.index("--out") + 1])
                out.mkdir(parents=True)
                (out / "run.log").write_text("")
                (out / "result.json").write_text(json.dumps({"stage": stage}))
                (out / "results.jsonl").write_text("".join(json.dumps(row) + "\n" for row in (passed, slow)))
                self.assertEqual([arguments[1], arguments[arguments.index("--item") + 1]], [str(root / "vplan/x_items.toml"), "PERF-02"])
                return subprocess.CompletedProcess(arguments, 1, "", "")
            for stage, found in (("simulation", {"copy: 900 cycles is outside its limits"}), ("elaboration", set())):
                with self.subTest(stage), mock.patch.object(mutate.toolchain, "run_regress", side_effect=regress):
                    outcome = mutate.run_check(root, "PERF-02")
                    self.assertEqual((outcome.code, outcome.found), (1, found))
                    self.assertIn("900 cycles is outside", outcome.log)
                shutil.rmtree(root / "out")
            with mock.patch.object(mutate.toolchain, "run_regress", side_effect=mutate.toolchain.NotRun("no tool")):
                self.assertEqual(mutate.run_check(root, "PERF-02")[:2], (3, "no tool"))
            with mock.patch.object(mutate.toolchain, "run_regress", return_value=subprocess.CompletedProcess([], 2, "", "a wrong table")):
                self.assertEqual(mutate.run_check(root, "PERF-03")[:2], (2, "PERF-03: error: a wrong table"))

    def test_a_check_without_an_answer_in_its_time(self):
        """It is an error of this check: no pass, no detection, and no end of the whole script."""
        late = subprocess.TimeoutExpired(["a command"], 7)
        patch = "What: a bug\nBlock: b\nCheck: PERF-02\nExpects: LATE\n"
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            (root / "vplan").mkdir()
            (root / "vplan/x_items.xlsx").write_bytes(b"")
            (root / "late.patch").write_text(patch)
            mutant = mutate.read_mutant(root / "late.patch")
            with mock.patch.object(mutate.toolchain, "run_regress", side_effect=late), mock.patch.object(mutate, "copy_design"), mock.patch.object(mutate, "apply", return_value=""):
                self.assertEqual(mutate.run_check(root, "PERF-02"), mutate.Outcome(2, "PERF-02: error: no result within 7 s"))
                self.assertEqual(mutate.judge(mutant, root), (1, "PERF-02 fails, but not with LATE: PERF-02: error: no result within 7 s"))
            with mock.patch.object(mutate.subprocess, "run", side_effect=late):
                self.assertEqual(mutate.run_check(root, "blocks"), mutate.Outcome(2, "blocks: error: no result within 7 s"))

    def test_an_item_with_a_formal_target_or_evidence_too(self):
        """Only its simulations run: the checkers are for --formal, and evidence needs the coverage of a whole regression."""
        formal, simulated = {"name": "f_a", "script": "regress/runners/formal.py"}, {"name": "t_a", "script": "regress/runners/sim.py"}
        evidence = {"name": "e_a", "script": "regress/runners/evidence.py"}
        with tempfile.TemporaryDirectory() as name:
            table = Path(name) / "x_items.toml"
            self.assertEqual(mutate._selection(table, "X-01"), ["--item", "X-01"])
            for tests, expected in (([formal, simulated], ["--test", "t_a"]), ([evidence, simulated], ["--test", "t_a"]), ([formal], ["--item", "X-01"]), ([simulated], ["--item", "X-01"])):
                table.write_text('[[item]]\nid = "X-01"\n' + "".join(f'[[item.test]]\nname = "{test["name"]}"\nscript = "{test["script"]}"\n' for test in tests))
                with self.subTest(tests=tests):
                    self.assertEqual(mutate._selection(table, "X-01"), expected)

    def test_every_reason_of_a_failing_run_is_seen(self):
        """A property of the design can fail too, and then the report that the patch names is not the first one."""
        rows = [{"test": "t_a", "class": "fail", "reason": "exit code 1", "first_error": "t_a seed 1: the exit code is 1", "directory": "runs/t_a"},
                {"test": "t_b", "class": "pass", "reason": "", "first_error": None, "directory": "runs/t_b"}]
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            (root / "vplan").mkdir()
            (root / "vplan/x_items.xlsx").write_bytes(b"")

            def regress(arguments, limit):
                run = Path(arguments[arguments.index("--out") + 1])
                for row, text in zip(rows, ("FAIL  t_a\n  the exit code is 1\n  STAT_CPL reads 1\n", "pass  t_b\n  not a reason\n")):
                    (run / row["directory"]).mkdir(parents=True)
                    (run / row["directory"] / "output.log").write_text(text)
                (root / "one.sv").write_text("  ap_waits: assert property (@(posedge clk) a |-> b);\n")
                (run / "runs/t_a/run.log").write_text("".join(f"one.sv:1:3: error: Assertion failed [tb.u @ {time}ps]\ntwo.sv:9: error: ap_kept: it changed [tb.u @ {time}ps]\n"
                                                                     for time in (5, 15)))
                (run / "runs/t_a/result.json").write_text('{"stage": "simulation"}')
                (run / "results.jsonl").write_text("".join(json.dumps(row) + "\n" for row in rows))
                return subprocess.CompletedProcess(arguments, 1, "", "")
            with mock.patch.object(mutate.toolchain, "run_regress", side_effect=regress):
                outcome = mutate.run_check(root, "STAT-03")
            self.assertEqual((outcome.code, outcome.found), (1, {"STAT_CPL reads 1", "ap_waits", "ap_kept: it changed"}))
            self.assertIn("t_a seed 1: the exit code is 1", outcome.log)

    def test_a_mutant_against_the_checkers(self):
        """It counts when the simulation confirms the counterexample, and when the design keeps the assertion without the mutant."""
        block, pair = (mutate.formal.Target(name, name, Path("x.sv"), 8, equivalence=name == "pair") for name in ("block", "pair"))

        def result(target, status, replayed=None):
            check = {"name": f"{target.name}/ap_x", "kind": "assert", "status": status, "depth": 3, "engine": "both", "replayed": replayed}
            return mutate.formal.Result(target, {}, [check], ["ap_x: violated at sample 2. The replay does not confirm it: why"] if status == "violated" else [])
        for target, without, planted, code, wanted in (
                (block, result(block, "bounded"), result(block, "violated", True), 0, "detected  one"), (block, result(block, "bounded"), result(block, "violated", False), 1, "does not confirm"),
                (block, result(block, "bounded"), result(block, "bounded"), 1, "ap_x holds"), (block, result(block, "unknown"), result(block, "violated", True), 1, "no good result"),
                (block, result(block, "violated", True), result(block, "violated", True), 1, "no good result"),
                (pair, result(pair, "unknown"), result(pair, "violated", True), 0, "no answer in time"), (pair, result(pair, "violated", True), result(pair, "violated", True), 1, "no good result")):
            mutant = mutate.Mutant("one", Path("one.patch"), "a bug", "a_block", "blocks", "ap_x", "ap_x", target.name)
            with self.subTest(wanted), tempfile.TemporaryDirectory() as name, contextlib.redirect_stdout(io.StringIO()) as said, \
                    mock.patch.object(mutate, "copy_design"), mock.patch.object(mutate, "apply", return_value=""), \
                    mock.patch.object(mutate, "check_formal", side_effect=lambda _, root: without if root.name == "good" else planted):
                self.assertEqual(mutate.try_formal([mutant], Path(name), 2), code)
                self.assertIn(wanted, said.getvalue())

    def test_an_item_without_a_tool_is_not_run(self):
        """A missing tool is no failure of the design, and the line names it."""
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            (root / "vplan").mkdir()
            (root / "vplan/x_items.xlsx").write_bytes(b"")

            def regress(arguments, limit):
                run = Path(arguments[arguments.index("--out") + 1])
                (run / "runs/t_a").mkdir(parents=True)
                (run / "runs/t_a/output.log").write_text("sim.py: not run: the UVM release is not here\n")
                (run / "results.jsonl").write_text(json.dumps({"test": "t_a", "class": "fail", "reason": "exit code 3", "first_error": None}) + "\n")
                return subprocess.CompletedProcess(arguments, 1, "", "")
            with mock.patch.object(mutate.toolchain, "run_regress", side_effect=regress):
                self.assertEqual(mutate.run_check(root, "PERF-02")[:2], (3, "sim.py: not run: the UVM release is not here"))

    def test_the_copies_get_the_uvm_release(self):
        """third_party/ is in no copy, so the release of the repository goes to them by its path."""
        seen = []
        with tempfile.TemporaryDirectory() as name, mock.patch.dict(mutate.os.environ), contextlib.redirect_stdout(io.StringIO()) as said, \
                mock.patch.object(mutate.toolchain, "find_uvm", return_value=Path("/a/uvm")), mock.patch.object(mutate, "copy_design"), \
                mock.patch.object(mutate, "run_check", side_effect=lambda *_: seen.append(mutate.os.environ["UVM_HOME"]) or mutate.Outcome(1, "start\nx: error: the cause")):
            self.assertEqual(mutate.main(["--out", str(Path(name) / "out"), "--only", sorted(path.stem for path in (ROOT / "mutants").glob("*.patch"))[0]]), 1)
        self.assertEqual(seen, ["/a/uvm"])
        self.assertIn("does not pass without the mutant: x: error: the cause", said.getvalue())

    def test_the_share_that_the_tests_find(self):
        chosen = [mutate.Mutant(name, Path(f"{name}.patch"), "a bug", "b", "blocks", "ap_x") for name in ("one", "two")]
        answers = {"good": (0, ""), "one": (1, "t_a seed 1: ap_x"), "two": (0, "every test passes")}
        for changes, code, wanted in (({}, 0, "1 of 2 mutants are detected"), ({"two": (2, "the patch does not fit")}, 1, "NOT RUN   two"),
                                      ({"two": (3, "no kirimasim")}, 3, "not run   two"), ({"good": (1, "t_a seed 1")}, 1, "so nothing above counts")):
            with self.subTest(wanted), contextlib.redirect_stdout(io.StringIO()) as said, \
                    mock.patch.object(mutate, "run_tests", side_effect=lambda root, *_: {**answers, **changes}[root.name]):
                self.assertEqual(mutate.try_tests(chosen, Path("out"), ["t_a"], 1, 2), code)
                self.assertIn(wanted, said.getvalue())

    def test_reports(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            (root / "a.sv").write_text("  ap_one: assert property (@(posedge clk) a);\n  ap_two: assert property (@(posedge clk) a\n"
                                       "                           |-> b);\n  cp_x: cover property (@(posedge clk) a);\n")
            log = "a.sv:1: error: Assertion failed [tb @ 1ps]\ntb.sv:9: error: CQ_TAIL: 1, expected 2 [tb @ 2ps]\nMEASURED error\n"
            self.assertEqual(mutate.detection.reported(log, root), {"Assertion failed [tb @ 1ps]", "ap_one", "CQ_TAIL: 1, expected 2 [tb @ 2ps]"})
            self.assertIn("ap_two", mutate.detection.reported("a.sv:3: error: Assertion failed [tb @ 1ps]", root))
            self.assertEqual(mutate.detection.reported("a.sv:4: error: Assertion failed [tb @ 1ps]", root), {"Assertion failed [tb @ 1ps]"})
            log = ("UVM_ERROR tb/a.sv(7) @ 25000: uvm_test_top.agent [CHECK] part one: got 1, expected 2\nUVM_FATAL tb/a.sv(8) @ 26000: uvm_test_top [CFG] no cfg\n"
                   "UVM_INFO tb/a.sv(9) @ 27000: uvm_test_top [SEEN] an error\nUVM_ERROR :    1\n[CHECK]     1\n")
            self.assertEqual(mutate.detection.reported(log, root), {"[CHECK] part one: got 1, expected 2", "[CFG] no cfg"})

    def test_only_what_a_simulation_reported_counts(self):
        """In whatever run it stands. No name of an identifier that is not declared, no argument of a run and no word about its end does."""
        built, stopped = '{"stage": "simulation"}', '{"stage": "elaboration"}'
        limit, typo = "a.sv:1: error: LIMIT: 3 slots, at least 4 [tb @ 1ps]\n", "a.sv:9: error: use of undeclared identifier 'ap_trc'\n"
        other = "a.sv:2: error: ap_trcd: too early [tb @ 1ps]\n"
        for expects, runs, wanted in (("LIMIT: 3 slots", (("", built), (limit, built)), 0), ("LIMIT:", ((limit, stopped), ("", built)), 1), ("LIMIT:", ((limit, None), ), 1),
                                      ("ap_trc", ((typo, stopped), ), 1), ("ap_trc", ((other, built), ), 1), ("ap_trcd", ((other, built), ), 0),
                                      ("+PART=0", ((limit, built), ), 1), ("exit code 1", ((limit, built), ), 1)):
            with self.subTest(expects=expects, runs=runs), tempfile.TemporaryDirectory() as name:
                root = Path(name)

                def simulate(*_, **__):
                    (root / "out").mkdir()
                    for number, (log, result) in enumerate(runs):
                        path = root / f"out/{f'bench_{number}' if number else 'bench'}.log"
                        path.write_text(log)
                        if result is not None:
                            path.with_suffix(".result.json").write_text(result)
                    return subprocess.CompletedProcess([], 1, f"FAIL     bench\n  +PART=0: {(runs[0][0] or runs[-1][0]).strip()}\n  +PART=0: exit code 1, without a normal end\n", "")
                with mock.patch.object(mutate, "copy_design"), mock.patch.object(mutate, "apply", return_value=""), mock.patch.object(mutate.subprocess, "run", side_effect=simulate):
                    self.assertEqual(mutate.judge(mutate.Mutant("one", Path("one.patch"), "a bug", "b", "bench", expects), root)[0], wanted)

    def test_a_self_test_with_parts(self):
        """What a part announces is no report of the bug, wherever it stands. A report that is missing is one only for a patch that says so."""
        legal = "PART fast: \nPART stray: BUS_STRAY\nUVM_ERROR a.sv(1) @ 5: t.m [BUS_STRAY] no burst\n"
        wrong = legal.replace("PART fast: \n", "PART fast: \nx.sv:7: error: ap_prot: it changed [tb.v @ 1ps]\nx.sv:7: error: ap_prot: twice [tb.v @ 1ps]\n")
        silent = "PART fast: \nPART stray: BUS_STRAY\nCHECKS 5\n"
        broken_off = "PART fast: \nPART stray: BUS_STRAY\nx.sv:3: fatal: STOP: no way on [tb @ 1ps]\n"
        for expects, seeds, wanted in (("BUS_STRAY", (legal, wrong), 1), ("ap_prot", (legal, wrong), 0), ("fast: unexpected ap_prot: twice", (legal, wrong), 0),
                                       ("stray: unexpected", (legal, wrong), 1), ("BUS_STRAY", (silent, legal), 1), ("stray: missing BUS_STRAY", (silent, legal), 0),
                                       ("stray: missing BUS_STRAY", (broken_off, legal), 1), ("STOP: no way on", (broken_off, legal), 0),
                                       ("stray: missing BUS_STRAY", (broken_off + "PART end:\n", legal), 0),
                                       ("fast: missing", (silent, legal), 1), ("seed 2: fast: unexpected ap_prot", (legal, wrong), 0),
                                       ("seed 1: fast: unexpected ap_prot", (legal, wrong), 1), ("ap_quiet", (legal, legal), 1), ("ap_quiet", (legal, wrong), 1), ("ap_pro", (legal, wrong), 1)):
            with self.subTest(expects=expects), tempfile.TemporaryDirectory() as name:
                root = Path(name)

                def simulate(*_, **__):
                    (root / "out").mkdir()
                    reasons = [f"  seed {seed}: {fault}" for seed, log in enumerate(seeds, 1) for fault in mutate.verdict.part_faults(log)]
                    for seed, log in enumerate(seeds, 1):
                        (root / f"out/bus_{seed}.log").write_text(log)
                        (root / f"out/bus_{seed}.result.json").write_text('{"stage": "simulation"}')
                    # The last one is a remark of the self-test, and no report
                    return subprocess.CompletedProcess([], 1, "\n".join(["FAIL     bus", *reasons, "  no part breaks ap_quiet"]), "")
                with mock.patch.object(mutate, "copy_design"), mock.patch.object(mutate, "apply", return_value=""), mock.patch.object(mutate.subprocess, "run", side_effect=simulate):
                    self.assertEqual(mutate.judge(mutate.Mutant("one", Path("one.patch"), "a bug", "b", "bus", expects), root)[0], wanted)


if __name__ == "__main__":
    unittest.main()
