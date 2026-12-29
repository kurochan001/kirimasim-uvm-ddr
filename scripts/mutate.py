# Copyright (c) 2026 The kirimasim-uvm-template Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Plant each bug of mutants/ in a copy of the design, and see that the check aimed at it fails.

    python3 scripts/mutate.py --out work/mutants [--only <mutant> ...] [--part 1/2]
    python3 scripts/mutate.py --out work/mutants --tests t_copy_rand t_cq_full [--seeds 2]
    python3 scripts/mutate.py --list

A mutant is a patch whose first lines say what it breaks:

    What: the bug, in one sentence
    Block: the block that it changes, a file of tb/ddr/ without its ending, or the directory of a part of the bench, such as
           tb/agents/apb
    Check: the simulation of tests/sims/run.py that must fail, or the ID of an item of the item table
    Expects: the label of the property, or a part of the message, that must report it. A self-test with parts counts only what
             a part did not announce, as "<part>: unexpected <label>: <message>", or "<part>: missing <label>". A report that
             is missing counts only when Expects says "missing". A name at an end of the text has to be whole: ap_trc is not
             ap_trcd. How a run ended, its arguments and an error of the build never count (detection.py)
    Formal: the property of a formal target that must break, as <label> or <target>/<label>. Only where there is one

A mutant counts as detected only when the design without it passes the same check, and the check
fails with what Expects names. A mutant that does not compile, or that fails for another reason, is
not detected. The repository itself is never changed.

With the ID of an item, kirimasim-regress runs the tests of this item and judges them, with the limits of the
column Measurements. This is for a bug that only makes the design slow, or that a UVM test alone finds. The formal
targets of the item are left out, since --formal is for them, and so is its evidence, which needs a whole regression.

With --tests the tests of tb/sim.toml stand in for the check of the patch, one after the other until one fails. This
says how many of the bugs the functional tests find by themselves, so a mutant that they miss is no error: the
exit code is 0 when the tests pass on the design without a mutant, and the last line gives the share.

--part 1/2 takes one of two parts, so that two machines can share the work. Each part has about half of the mutants of
each check, since a check can take much longer than another. No mutant is in two parts, and all parts together have all.

Without --tests and --formal, <out>/mutants.json has the result of each mutant, for the sign-off record.

Exit codes: 0 every mutant is detected, 1 one is not, 2 the command line is wrong, 3 a tool is
missing, so something was not run, 4 there is no mutant.
"""

from __future__ import annotations

import argparse
import dataclasses
import json
import os
import re
import shutil
import subprocess
import sys
import tomllib
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from typing import NamedTuple, Sequence

import detection
import formal
import items
import regression
import sim
import toolchain
import verdict

ROOT = Path(__file__).resolve().parent.parent
COPIED = ("docs/strategy", "project.toml", "regress/runners", "rtl", "scripts", "sw", "tb", "tests/sims", "tools.lock.json", "vplan")
SCHEMA = "kirimasim-uvm-template.mutants/1"
KEYS = ("What", "Block", "Check", "Expects")
FORMAL = "Formal"                                     # the assertion that a formal checker breaks. Only a formal target has one
ITEM = re.compile(r"[A-Z][A-Z0-9-]*-[0-9]+")          # the ID of an item, where a simulation has a name in small letters
ITEM_LIMIT = 3600                                     # seconds for all runs of an item. The item table limits each run by itself
EXIT_CODE = re.compile(r"\bexit code\b")               # how a run ended, which is no report
PLACE = re.compile(r" \[\S+ @ \w+\]$")               # where and when, at the end of a message of kirimasim


class MutantError(Exception):
    """A patch is not a mutant as the head of this file describes it."""


@dataclass(frozen=True)
class Mutant:
    name: str
    path: Path
    what: str
    block: str
    check: str
    expects: str
    formal: str = ""
    target: str = ""   # the formal target, when it is not the block: the pair of an equivalence


def read_mutant(path: Path) -> Mutant:
    head, values = path.read_text(encoding="utf-8").split("\n--- ", 1)[0], {}
    for line in head.splitlines():
        key, colon, value = line.partition(": ")
        if key not in (*KEYS, FORMAL) or not colon or not value.strip() or key in values:
            raise MutantError(f"{path.name}: the line {line!r} is not one of {', '.join((*KEYS, FORMAL))}, each once")
        values[key] = value.strip()
    if not set(KEYS) <= set(values):
        raise MutantError(f"{path.name}: {', '.join(key for key in KEYS if key not in values)} is missing")
    target, _, label = values.get(FORMAL, "").rpartition("/")
    return Mutant(path.stem, path, *(values[key] for key in KEYS), label, target or values["Block"])


def part_of(chosen: Sequence[Mutant], part: tuple[int, int]) -> list[Mutant]:
    number, count = part
    return sorted(chosen, key=lambda mutant: (mutant.check, mutant.name))[number - 1::count]


def part(text: str) -> tuple[int, int]:
    """2/3 as (2, 3)."""
    found = re.fullmatch(r"([1-9][0-9]?)/([1-9][0-9]?)", text)
    if found is None or int(found[1]) > int(found[2]):
        raise argparse.ArgumentTypeError(f"{text} is no part such as 1/2")
    return int(found[1]), int(found[2])


def copy_design(target: Path) -> None:
    for name in COPIED:
        source = ROOT / name
        if source.is_dir():
            shutil.copytree(source, target / name, ignore=shutil.ignore_patterns("__pycache__"))
        elif source.is_file():  # a new project may have no tb/ yet
            shutil.copy2(source, target / name)


class Outcome(NamedTuple):
    """What the simulations of a check gave."""
    code: int
    log: str                             # what the command said
    found: frozenset[str] = frozenset()  # what the runs reported (detection.py)
    notes: tuple[str, ...] = ()          # what else explains a failure, which detects nothing


def run_check(root: Path, check: str, stop_at: str = "") -> Outcome:
    """The simulation in the copy `root`. Its later runs may be left out once one has reported `stop_at`.

    A check without an answer in its time is an error: it neither passes nor detects anything, and the other checks go on."""
    try:
        return _run_check(root, check, stop_at)
    except subprocess.TimeoutExpired as late:
        return Outcome(2, f"{check}: error: no result within {late.timeout:.0f} s")


def _run_check(root: Path, check: str, stop_at: str) -> Outcome:
    out = root / "out"
    if ITEM.fullmatch(check):
        return run_item(root, check, out)
    done = subprocess.run([sys.executable, str(root / "tests/sims/run.py"), "--out", str(out), "--only", check],
                          capture_output=True, text=True, errors="replace", timeout=1200, env={**os.environ, "SIMS_STOP_AT": stop_at})
    # The self-test of an agent has a log for each seed, and a bench of the design one for each variant
    found = set()
    for path in (out / f"{check}.log", *sorted(out.glob(f"{check}_[0-9]*.log"))):
        if path.is_file():
            seed = path.stem.removeprefix(check).lstrip("_")
            found |= detection.of_run(path.read_text(encoding="utf-8"), verdict.read_result(path.with_suffix(".result.json")), root, seed)
    notes = [line.strip() for line in done.stdout.splitlines() if line.startswith("  ")]
    return Outcome(done.returncode, done.stdout + done.stderr, frozenset(found), tuple(dict.fromkeys(notes)))


def run_item(root: Path, item: str, out: Path) -> Outcome:
    """The same for the tests of an item, which kirimasim-regress runs and judges. Every reason of a run that fails counts, and what each
    assertion that failed said: a property that fails too can stand before the report that the patch names."""
    try:
        table = items.find_workbook(root / "vplan").with_suffix(".toml")
        done = toolchain.run_regress(["run", str(table), "--root", str(root), *_selection(table, item), "--jobs", "1", "--out", str(out / item)], limit=ITEM_LIMIT)
    except toolchain.NotRun as error:
        return Outcome(3, str(error))
    except toolchain.ToolError as error:
        return Outcome(2, f"{item}: error: {error}")
    results = out / item / "results.jsonl"
    if not results.is_file():
        return Outcome(2, f"{item}: error: {(done.stderr or done.stdout).strip()}")
    rows = [json.loads(line) for line in results.read_text(encoding="utf-8").splitlines()]
    if any(row["reason"] == "exit code 3" for row in rows):     # what a runner of this repository gives without a tool
        logs = sorted((out / item).rglob("output.log"))
        said = logs[0].read_text(encoding="utf-8", errors="replace").strip() if logs else ""
        return Outcome(3, said.splitlines()[-1] if said else "a runner misses a tool")
    said, found = [], set()
    for row in rows:
        if row["class"] == "pass":
            continue
        place = out / item / row.get("directory", "")
        log = place / "output.log"
        more = [line.strip() for line in log.read_text(encoding="utf-8", errors="replace").splitlines() if line.startswith("  ")] if log.is_file() else []
        reasons = list(dict.fromkeys([row["first_error"] or row["reason"], *more]))
        runs = [(run, verdict.read_result(run.with_name("result.json"))) for run in place.rglob("run.log")]
        seen = set().union(*(detection.of_run(run.read_text(encoding="utf-8", errors="replace"), result, root) for run, result in runs))
        broken = sorted({PLACE.sub("", text) for text in seen if not text.startswith("Assertion failed")})
        said += [f"{row['test']}: error: {text}" for text in dict.fromkeys([*reasons, *broken])]
        # A limit of a measurement is a reason of the judge alone. A run that did not get to the simulation has nothing to say.
        if any(detection.simulated(result) for _, result in runs):
            found |= {*broken, *(reason for reason in reasons if not EXIT_CODE.search(reason))}
    return Outcome(done.returncode, "\n".join(said), frozenset(found))


def _selection(table: Path, item: str) -> list[str]:
    """The item, or its simulations by their names when it has a formal target or evidence too. The runs of one item are no evidence for it."""
    listed = tomllib.loads(table.read_text(encoding="utf-8"))["item"] if table.is_file() else []
    tests = [test for entry in listed if entry["id"] == item for test in entry.get("test", [])]
    simulated = [test["name"] for test in tests if not test.get("script", "").endswith(("/formal.py", "/evidence.py"))]
    if not simulated or len(simulated) == len(tests):
        return ["--item", item]
    return [word for name in simulated for word in ("--test", name)]


def _first_report(log: str) -> str:
    lines = [line.strip() for line in log.splitlines() if line.strip()]
    return next((line for line in lines if "error" in line), lines[-1] if lines else "it says nothing")


def judge(mutant: Mutant, root: Path) -> tuple[int, str]:
    """0 and the report that detected it, or 1 or 3 and the reason."""
    copy_design(root)
    reason = apply(mutant.path, root)
    if reason:
        return 1, reason
    code, log, found, notes = run_check(root, mutant.check, mutant.expects)
    if code == 3:
        return 3, log.strip()
    if code == 0:
        return 1, f"{mutant.check} passes"
    hits = sorted(text for text in found if detection.names(mutant.expects, text))
    if not hits:
        said = [*sorted(found)[:3], *(note for note in notes if note not in found)] or [_first_report(log)]
        return 1, f"{mutant.check} fails, but not with {mutant.expects}: {'; '.join(said[:4])}"
    return 0, hits[0]


def apply(patch: Path, root: Path) -> str:
    """Plant the bug in the copy `root`. The answer is empty, or says why the patch does not fit.

    The lines around a change have to fit too. The command `patch` of macOS says nothing when they do not, and that of GNU
    does, so neither may pass over them."""
    patched = subprocess.run(["patch", "--batch", "--forward", "--fuzz=0", "-p1", "-d", str(root), "-i", str(patch.resolve())], capture_output=True, text=True)
    return f"the patch does not fit the design: {patched.stdout.strip()}" if patched.returncode != 0 or "fuzz" in patched.stdout else ""


def check_formal(target: str, root: Path) -> formal.Result:
    """Both checkers on the target in the copy `root`, and the replay of every counterexample."""
    # The second run for far covers says nothing about a mutant, so it is left out.
    chosen = [dataclasses.replace(one, cover_depth=0) for one in formal.targets(root / "docs/strategy/blocks.toml", [target], root, root / "out")]
    return formal.run(chosen, formal.CHECKERS, root / "out", root, formal.Limits(), 2)[0]


def judge_formal(mutant: Mutant, result: formal.Result) -> tuple[int, str]:
    """0 when the checkers break the assertion that the patch names, and the simulation breaks it at the same sample."""
    broken = {check["name"].rpartition("/")[2]: check for check in result.checks if check["status"] == "violated"}
    if mutant.formal not in broken:
        return 1, f"{mutant.formal} holds. Broken: {', '.join(broken) or 'nothing'}" + "".join(f"; {text}" for text in result.problems[:2])
    check = broken[mutant.formal]
    if not check.get("replayed"):
        return 1, next(text for text in result.problems if text.startswith(f"{mutant.formal}: violated"))
    return 0, f"{mutant.formal} at sample {check['depth'] - 1} with {check['engine']}, and in the replay"


def try_formal(chosen: list[Mutant], out: Path, jobs: int) -> int:
    """Each mutant with a line Formal against the checkers. The design without a mutant has to keep the same assertions."""
    chosen = [mutant for mutant in chosen if mutant.formal]
    if not chosen:
        print("nothing to check: a mutant with a line Formal")
        return 4
    targets = sorted({mutant.target for mutant in chosen})
    for name in ("good", *(mutant.name for mutant in chosen)):
        (out / name).mkdir()

    def one(mutant: Mutant) -> tuple[int, str]:
        copy_design(out / mutant.name)
        reason = apply(mutant.path, out / mutant.name)
        return (1, reason) if reason else judge_formal(mutant, check_formal(mutant.target, out / mutant.name))
    copy_design(out / "good")
    try:
        with ThreadPoolExecutor(max_workers=jobs) as pool:
            good = dict(zip(targets, pool.map(lambda target: check_formal(target, out / "good"), targets)))
            outcomes = list(pool.map(one, chosen))
    except toolchain.NotRun as error:
        print(f"not run: {error}")
        return 3
    for number, mutant in enumerate(chosen):
        without = good[mutant.target]
        status = {check["name"].rpartition("/")[2]: check["status"] for check in without.checks}.get(mutant.formal, "missing")
        # No checker shows in time that the two forms of the CRC are equal at 64 bits, and a difference is still a difference.
        if status == formal.UNKNOWN and without.target.equivalence and outcomes[number][0] == 0:
            outcomes[number] = (0, outcomes[number][1] + ". Without the mutant there is no answer in time")
        elif status != "bounded":
            outcomes[number] = (1, f"{mutant.formal} has no good result without the mutant: {status}")
        state, detail = outcomes[number]
        print(f"{'MISSED' if state else 'detected':<9} {mutant.name:<24} {detail.splitlines()[0][:200]}")
    print(f"{sum(not state for state, _ in outcomes)} of {len(chosen)} mutants give a counterexample that the simulation confirms")
    return 1 if any(state for state, _ in outcomes) else 0


def run_tests(root: Path, tests: list[str], seeds: int, patch: Path | None) -> tuple[int, str]:
    """0 when every test passes in the copy `root`, 1 and the first failure, or 2 or 3 when nothing could run."""
    copy_design(root)
    reason = apply(patch, root) if patch is not None else ""
    if reason:
        return 2, reason
    for test in tests:
        for seed in range(1, seeds + 1):
            out = root / "out" / f"{test}-{seed}"
            done = subprocess.run([sys.executable, str(root / "regress/runners/sim.py"), "--test", test, "--seed", str(seed), "--out", str(out), "--no-cov", "--timeout", "900"],
                                  cwd=root, capture_output=True, text=True, errors="replace")
            if done.returncode == 3:
                return 3, done.stderr.strip()
            if not (out / "run.json").is_file():
                return 2, (done.stderr or done.stdout).strip()
            if done.returncode != 0:
                log = (out / "run.log").read_text(encoding="utf-8", errors="replace")
                messages = sorted(detection.reported(log, root)) or [line.strip() for line in log.splitlines() if line.startswith(("UVM_ERROR", "UVM_FATAL")) and "[" in line]
                return 1, f"{test} seed {seed}: {messages[0] if messages else done.stdout.strip().splitlines()[1].strip()}"
    return 0, "every test passes"


def try_tests(chosen: list[Mutant], out: Path, tests: list[str], seeds: int, jobs: int) -> int:
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        good = pool.submit(run_tests, out / "good", tests, seeds, None)
        found = {mutant.name: pool.submit(run_tests, out / mutant.name, tests, seeds, mutant.path) for mutant in chosen}
        for mutant in chosen:
            state, detail = found[mutant.name].result()
            print(f"{('MISSED', 'detected', 'NOT RUN', 'not run')[state]:<9} {mutant.name:<24} {detail.splitlines()[0][:170]}", flush=True)
        state, detail = good.result()
    states = [entry.result()[0] for entry in found.values()]
    if state != 0:
        print(f"The design without a mutant does not pass, so nothing above counts: {detail}")
        return 3 if state == 3 else 1
    print(f"{states.count(1)} of {len(states)} mutants are detected by these tests")
    return 1 if 2 in states else 3 if 3 in states else 0


def main(argv: Sequence[str] | None = None) -> int:
    mutants = {path.stem: path for path in sorted((ROOT / "mutants").glob("*.patch"))}
    parser = argparse.ArgumentParser(description="Plant each bug of mutants/ and see that its check finds it.")
    parser.add_argument("--out", type=Path, help="a new directory for the copies and the logs")
    parser.add_argument("--only", nargs="+", choices=list(mutants), default=list(mutants), metavar="MUTANT", help="the mutants to run; --list names them")
    parser.add_argument("--part", type=part, default=(1, 1), metavar="N/M", help="only the N-th of M parts of the chosen mutants")
    parser.add_argument("--tests", nargs="+", metavar="TEST", help="run these tests of tb/sim.toml instead of the check that each patch names")
    parser.add_argument("--formal", action="store_true", help="let the formal checkers break the assertion that the line Formal names, and replay it")
    parser.add_argument("--seeds", type=int, default=1, help="with --tests: the seeds 1 to this number (default: 1)")
    parser.add_argument("--jobs", type=int, default=4, help="with --tests or --formal: the number of designs at a time (default: 4)")
    parser.add_argument("--list", action="store_true", help="list the mutants and run nothing")
    options = parser.parse_args(argv)
    if not mutants:
        print("nothing to check: mutants/*.patch")
        return 4
    try:
        chosen = part_of([read_mutant(mutants[name]) for name in options.only], options.part)
    except MutantError as error:
        print(error)
        return 1
    if not chosen:
        print(f"nothing to check: the part {options.part[0]}/{options.part[1]} has no mutant")
        return 4
    if options.list:
        for mutant in chosen:
            print(f"{mutant.name:<24} {mutant.check:<12} {mutant.expects:<28} {mutant.what}")
        return 0
    if options.out is None:
        parser.error("give --out or --list")
    if shutil.which("patch") is None:
        print("not run: the command patch is not found")
        return 3
    uvm = toolchain.find_uvm(toolchain.load_lock())
    if uvm is not None:
        os.environ["UVM_HOME"] = str(uvm)  # a copy of the design has no third_party/
    out = options.out.resolve()
    if out.exists():
        parser.error(f"{options.out} exists already; name a new directory")
    if options.formal:
        out.mkdir(parents=True)
        return try_formal(chosen, out, options.jobs)
    if options.tests:
        out.mkdir(parents=True)
        return try_tests(chosen, out, options.tests, options.seeds, options.jobs)
    source = regression.source_state(ROOT)
    (out / "good").mkdir(parents=True)
    copy_design(out / "good")
    with ThreadPoolExecutor(max_workers=4) as pool:
        checks = sorted({mutant.check for mutant in chosen})
        good = dict(zip(checks, pool.map(lambda check: run_check(out / "good", check), checks)))
        for mutant in chosen:
            (out / mutant.name).mkdir()
        outcomes = list(pool.map(lambda mutant: judge(mutant, out / mutant.name) if good[mutant.check].code == 0 else
                                 (good[mutant.check].code, f"{mutant.check} does not pass without the mutant: {_first_report(good[mutant.check].log)}"), chosen))
    found = []
    for mutant, (state, detail) in zip(chosen, outcomes):
        found.append({"name": mutant.name, "what": mutant.what, "check": mutant.check, "state": {0: "detected", 3: "not run"}.get(state, "missed")})
        print(f"{found[-1]['state'].replace('missed', 'MISSED'):<9} {mutant.name:<24} {detail.splitlines()[0][:140] if detail else ''}")
    (out / "mutants.json").write_text(json.dumps({"schema": SCHEMA, "source": source, "mutants": found}, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    states = [state for state, _ in outcomes]
    return 1 if any(state not in (0, 3) for state in states) else max(states, default=0)


if __name__ == "__main__":
    sys.exit(main())
