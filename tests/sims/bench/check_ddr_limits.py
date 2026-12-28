# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""LIM-05. Read a functional regression and the separate ddr_rules_limits self-test.

    python3 tests/sims/bench/check_ddr_limits.py work/review-d5-final/sim work/sims

Each timing path needs an exact hit at both speeds. The phase-0 software commands cannot meet TRP_MRS at
the device settings. Its evidence comes only from the isolated exact and one-slot-short pairs of D4.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from harness import finished, verdict  # noqa: E402
from sims_ddr_rules import REPORT, wrong_reports  # noqa: E402

TESTS = {"t_bank_limits": ("LIM-01", 3), "t_rank_limits": ("LIM-02", 3),
         "t_refresh_limits": ("LIM-03", 3), "t_limits": ("LIM-05", 5)}
SPEEDS = ("1600", "2400")
PATHS = {"TRCD", "TRAS", "TRC", "TRC_REF", "TRRD_L", "TRRD_S", "TFAW", "TRP", "TRP_REF", "TRP_MRS",
         "TCCD_L_RD", "TCCD_S_RD", "TCCD_L_WR", "TCCD_S_WR", "TRTW", "TWTR_L", "TWTR_S", "TRTP", "TWR", "TRFC"}
ISOLATED = "TRP_MRS"
EXACT = re.compile(r"^UVM_INFO .*? \[EXACT\] (\w+) DDR4_(1600|2400)((?: [A-Z0-9_]+=\d+)+)$", re.MULTILINE)
MISSING = re.compile(r"^UVM_INFO .*? \[RULES\] ddr_rules at the PHY interface: \d+ rules looked at, 0 reports, limits never met exactly:(.*)$", re.MULTILINE)


def read_run(directory: Path, test: str, seed: int) -> tuple[str, str, Counter[str]]:
    run = json.loads((directory / "run.json").read_text(encoding="utf-8"))
    result = json.loads((directory / "result.json").read_text(encoding="utf-8"))
    log = (directory / "run.log").read_text(encoding="utf-8")
    if (run["build"] != "ddr_mc" or run["test"] != test or run["seed"] != seed or run["passed"] is not True or not run["digest"]
            or result["seed"] != seed or f"+UVM_TESTNAME={test}" not in result["args"]
            or not re.search(rf"^kirimasim: info: .* seed={seed} args:", log, re.MULTILINE)):
        raise ValueError(f"{test} seed {seed} has missing or inconsistent run evidence")
    judged = verdict.judge(log, result, 0, test, "scoreboard")
    if not judged.passed:
        raise ValueError(f"{test} seed {seed}: {judged.reasons[0]}")
    rows = EXACT.findall(log)
    if len(rows) != 1 or rows[0][0] != test:
        raise ValueError(f"{test} seed {seed} needs one EXACT line for this test")
    _, speed, text = rows[0]
    if re.findall(r"\[LIMITS\] DDR4_(\d+) ", log) != [speed] * 3:
        raise ValueError(f"{test} seed {seed} has inconsistent speed settings")
    pairs = [word.split("=") for word in text.split()]
    counts = Counter({path: int(count) for path, count in pairs})
    missing = MISSING.findall(log)
    if (len(pairs) != len(PATHS) or set(counts) != PATHS or len(missing) != 1
            or set(missing[0].split()) != {path for path, count in counts.items() if not count}):
        raise ValueError(f"{test} seed {seed} has missing or inconsistent path counts")
    return run["digest"], speed, counts


def integrated(root: Path) -> dict[str, Counter[str]]:
    needed = {(test, seed) for test, (_, seeds) in TESTS.items() for seed in range(1, seeds + 1)}
    totals = {speed: Counter() for speed in SPEEDS}
    speeds = {test: set() for test in TESTS}
    builds = set()
    for line in (root / "results.jsonl").read_text(encoding="utf-8").splitlines():
        row = json.loads(line)
        if row["test"] not in TESTS:
            continue
        test, seed = row["test"], row["seed"]
        if type(seed) is not int or (test, seed) not in needed:
            raise ValueError(f"unexpected or repeated {test} seed {seed}")
        needed.remove((test, seed))
        if (row["kind"] != "test" or row["item"] != TESTS[test][0] or row["class"] != "pass" or row["exit_code"] != 0
                or row["directory"] != f"runs/{test}/{seed}/attempt-1" or row["attempt"] != 1):
            raise ValueError(f"{test} seed {seed} needs a passing first attempt for {TESTS[test][0]}")
        digest, speed, counts = read_run(root / row["directory"] / "out", test, seed)
        builds.add(digest)
        totals[speed].update(counts)
        speeds[test].add(speed)
    if needed:
        raise ValueError(f"missing runs: {sorted(needed)}")
    if len(builds) != 1:
        raise ValueError("the tests do not share one build")
    for test in TESTS:
        if speeds[test] != set(SPEEDS):
            raise ValueError(f"{test} did not run at both speeds")
    return totals


def isolated(root: Path) -> None:
    log = (root / "ddr_rules_limits.log").read_text(encoding="utf-8")
    result = json.loads((root / "ddr_rules_limits.result.json").read_text(encoding="utf-8"))
    reasons, seen = wrong_reports(log)
    reasons.extend(finished(result["exit_code"], result))
    if (result["exit_code"] != 1 or "--fail-on-error" not in result["args"] or result["reports"]["fatal"] != 0
            or result["reports"]["error"] != len(REPORT.findall(log))
            or result["reports"]["assertion_failures"] != 0 or reasons or verdict.part_faults(log) or not re.search(r"^CHECKS [1-9]\d*$", log, re.MULTILINE)
            or "tests/sims/ddr/tb_ddr_limits.sv" not in result["args"] or result["stage"] != "simulation"
            or {f"{place}/{path}" for path in PATHS for place in ("phy", "pins")} - seen):
        raise ValueError(f"invalid ddr_rules_limits evidence: {reasons[:1]}")
    lines = Counter(log.splitlines())
    for speed in SPEEDS:
        for variant in range(5):  # PRE and PREA to MRS and ZQCL, also PRE on a closed bank
            for phase in range(4):
                part = f"PART {speed}_{ISOLATED}_{variant}_phase_{phase}"
                if lines[f"{part}_at:"] != 1 or lines[f"{part}_below: phy/{ISOLATED} pins/{ISOLATED}"] != 1:
                    raise ValueError(f"missing or repeated isolated pair for {part}")


def check(regression: Path, sims: Path) -> None:
    totals = integrated(regression)
    isolated(sims)
    for speed in SPEEDS:
        missing = sorted(path for path in PATHS - {ISOLATED} if not totals[speed][path])
        if missing:
            raise ValueError(f"DDR4-{speed} has no integrated exact hit for {', '.join(missing)}")
        print(f"DDR4-{speed} integrated", *(f"{path}={totals[speed][path]}" for path in sorted(PATHS - {ISOLATED})))
        print(f"DDR4-{speed} isolated {ISOLATED} 20 exact and 20 one slot below")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("regression", type=Path)
    parser.add_argument("sims", type=Path)
    args = parser.parse_args()
    try:
        check(args.regression, args.sims)
    except (OSError, ValueError, KeyError, TypeError) as error:
        sys.exit(f"FAIL LIM-05: {error}")
    print("pass LIM-05 exact paths")
