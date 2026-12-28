# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""The tests of the monitors of the commands and of the checker ddr_rules (docs/notes/d4-rules.md).

`ddr_mon` compares what both monitors give with what a bench drove. The others send slots to a checker at the PHY interface and to
one at the pins. A line "PART <name>: <place>/<rule> ..." in the log says what the checkers must report until the next one, and a
line "WANT <place>/<rule> ..." adds to it. Exactly these reports have to follow, each as often as it is named. Each rule belongs to
one of the benches, and at least one part has to break it, at each place where it is looked at.
"""

from __future__ import annotations

import re
from collections import Counter
from functools import partial
from pathlib import Path

from harness import ROOT, counted, finished, simulate

HOME, TESTS = "tb/ddr", "tests/sims/ddr"
FILES = [f"{HOME}/{name}.sv" for name in ("ddr_pkg", "dfi_if", "ddr4_if", "ddr_rules_pkg", "ddr_cmd_if", "dfi_mon", "pin_mon")]
CHECKER = [*FILES, f"{HOME}/ddr_rules.sv", f"{TESTS}/slot_driver.sv"]

# The rules that each bench breaks: the first and the last one of each piece of the list in ddr_rules_pkg.sv
OWNERS = {
    "state": (("PIN_X", "ODT"), ("ACT_OPEN", "REF_NEXT"), ("WRDATA_EN", "HANDOVER")),
    "start": (("RESET_LOW", "ENABLE_EARLY"),),
    "limits": (("TRCD", "TRFC"),),
    "refresh": (("REF_EARLY", "REF_DRAIN"), ("DEV_POSTPONED", "DEV_ROW")),
    "deadlines": (("REF_IDLE", "URGENT_CMD"),),
}
# Where a rule is not looked at
NOT_AT = {
    "phy": (("ODT", "ODT"), ("CK_STABLE", "CK_STABLE"), ("DEV_POSTPONED", "DEV_ROW")),
    "pins": (("STABLE", "STABLE"), ("ENABLE_EARLY", "ENABLE_EARLY"), ("REF_NEXT", "REF_NEXT"), ("WRDATA_EN", "URGENT_CMD")),
}

ANNOUNCED = re.compile(r"^(?:PART ([^:]+):|WANT)(.*)$")
REPORT = re.compile(r"\b(?:error|fatal): ([A-Z][A-Z0-9_]*): .* at the (PHY interface|pins)\b")
ANY = re.compile(r"\b(?:error|fatal): (.*)")


def rules() -> list[str]:
    """The names of the rules, in the order of the package."""
    text = (ROOT / HOME / "ddr_rules_pkg.sv").read_text(encoding="utf-8")
    body = re.sub(r"//.*", "", re.search(r"typedef enum int \{(.*?)\} rule_e;", text, re.DOTALL)[1])
    return re.findall(r"\w+", body)[:-1]


def between(pieces: tuple[tuple[str, str], ...]) -> set[str]:
    names = rules()
    return {name for first, last in pieces for name in names[names.index(first):names.index(last) + 1]}


def wrong_reports(log: str) -> tuple[list[str], set[str]]:
    """What differs between the reports that a log announces and those that it has, and everything that a part has broken."""
    reasons, seen = [], set()
    name, want, got = "the start", Counter(), Counter()

    def close() -> None:
        if want != got:
            reasons.append(f"{name}: {' '.join((want - got).elements()) or 'nothing'} is missing, {' '.join((got - want).elements()) or 'nothing'} is too much")

    parts = 0
    for line in log.splitlines():
        if found := ANNOUNCED.match(line):
            if found[1] is not None:
                close()
                name, want, got, parts = found[1], Counter(), Counter(), parts + 1
            want.update(found[2].split())
        elif found := REPORT.search(line):
            got[("pins/" if found[2] == "pins" else "phy/") + found[1]] += 1
            seen.add(("pins/" if found[2] == "pins" else "phy/") + found[1])
        elif found := ANY.search(line):
            reasons.append(found[1])
    close()
    return reasons if parts else [*reasons, "the log has no part"], seen


def bench(work: Path, name: str, top: str, arguments: tuple[str, ...] = ("--seed=1",), owner: str = "") -> list[str]:
    code, log, result = simulate(work, name, [*CHECKER, f"{TESTS}/{top}.sv", *arguments])
    reasons, seen = wrong_reports(log)
    if not re.search(r"^CHECKS [1-9]\d*$", log, re.MULTILINE):
        reasons.append("the log has no count of checks")
    for place, absent in NOT_AT.items():
        reasons += [f"no part breaks {place}/{rule}" for rule in sorted(between(OWNERS.get(owner, ())) - between(absent)) if f"{place}/{rule}" not in seen]
    return (finished(code, result) + reasons)[:12]


def numbers() -> dict[str, tuple[int, int]]:
    """The rows of section 5.3 with a number for DDR4-1600 and one for DDR4-2400, from the text of the specification."""
    text = (ROOT / "vplan/spec.txt").read_text(encoding="utf-8")
    rows = re.findall(r"^ *\[5\.3#\d+\] \(row\) (?:\w+\.)?(\w+) \| (0x[0-9A-Fa-f]+|\d+) \| (0x[0-9A-Fa-f]+|\d+)(?: \||$)", text, re.MULTILINE)
    return {name: (int(slow, 0), int(fast, 0)) for name, slow, fast in rows}


def ddr_mon(work: Path) -> list[str]:
    reasons = counted(work, "ddr_mon", [*FILES, f"{TESTS}/tb_ddr_mon.sv", "--seed=1"])
    log = (work / "ddr_mon.log").read_text(encoding="utf-8", errors="replace")
    given = {name: (int(slow), int(fast)) for name, slow, fast in re.findall(r"^SPEC (\w+) (\d+) (\d+)$", log, re.MULTILINE)}
    wanted = numbers()
    return reasons + [f"{name} is {given.get(name)} in ddr_rules_pkg.sv, and {wanted.get(name)} in section 5.3"
                      for name in sorted(given.keys() | wanted.keys()) if given.get(name) != wanted.get(name)]


SIMS = {
    "ddr_mon": ddr_mon,
    **{f"ddr_rules_{name}": partial(bench, name=f"ddr_rules_{name}", top=f"tb_ddr_{name}", owner=name) for name in OWNERS if name != "deadlines"},
    # The same bench as for the refresh. Both together would be too long for one simulation
    "ddr_rules_deadlines": partial(bench, name="ddr_rules_deadlines", top="tb_ddr_refresh", arguments=("--seed=1", "+DEADLINES"), owner="deadlines"),
    "ddr_rules_random": partial(bench, name="ddr_rules_random", top="tb_ddr_random"),
    # The long waits of the start and the interval of the device at their full length
    "ddr_rules_full_1600": partial(bench, name="ddr_rules_full_1600", top="tb_ddr_start", arguments=("--seed=1", "+FULL=1600")),
    "ddr_rules_full_2400": partial(bench, name="ddr_rules_full_2400", top="tb_ddr_start", arguments=("--seed=1", "+FULL=2400")),
    "ddr_rules_full_refresh": partial(bench, name="ddr_rules_full_refresh", top="tb_ddr_refresh", arguments=("--seed=1", "+FULL=1")),
}
