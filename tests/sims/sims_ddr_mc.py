# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""The simulations of this project.

`regs_limits` checks the generated register block without UVM. Those that start with `mc_` give a block of rtl/ random
inputs and compare it with a model of the bench. Those that start with `ddr_mc_` do so with the whole design, and
`ddr_mc_perf` measures section 7.2 of the specification. `mc_checks` tries the judgements that they use by themselves.
`mc_limit_covers` checks the covers of the limits, on which the item LIM-07 rests. In `ddr_mc_again`, software disables the block and enables it again as soon as it can. Those that start with `d0_` are the
trials of step D0 (docs/notes/d0-trials.md), in a short form.
"""

from __future__ import annotations

import json
import re
from collections import Counter
from pathlib import Path
from typing import Callable

import gen_regs
import limit_covers
from harness import ROOT, counted, finished, nothing_more_to_learn, simulate, sources

MC = "tests/sims/mc"
TRIALS = "docs/notes/d0-trials"
PINS = [f"{TRIALS}/{name}.sv" for name in ("trial_pkg", "trial_source", "trial_phy", "trial_dram", "trial_rules", "tb_pins")]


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


def _block(name: str, blocks: tuple[str, ...], *variants: str) -> Callable[[Path], list[str]]:
    """The bench tb_<name> with the blocks, once for each variant. The log of the first one has the name of the simulation."""
    def run(work: Path) -> list[str]:
        files = [f"rtl/{block}.sv" for block in blocks] + [f"{MC}/tb_{name}.sv"]
        return [f"{variant or 'default'}: {reason}" for number, variant in enumerate(variants or ("",))
                for reason in counted(work, name if number == 0 else f"{name}_{number}", [*files, *variant.split(), "--seed=1"])]
    return run


def _design(name: str, *variants: str, bench: str = "tb_ddr_mc") -> Callable[[Path], list[str]]:
    """A bench of the whole design, once for each variant."""
    def run(work: Path) -> list[str]:
        files = [*sources("ddr_mc"), f"{MC}/mc_check_pkg.sv", f"{MC}/{bench}.sv"]
        reasons = []
        for number, variant in enumerate(variants):
            run_name = name if number == 0 else f"{name}_{number}"
            reasons += [f"{variant}: {reason}" for reason in counted(work, run_name, [*files, *variant.split()])]
            if nothing_more_to_learn(work, run_name):
                break
        return reasons
    return run


def d0_pins(work: Path) -> list[str]:
    """Trial 1: a real pattern of commands at the pins, with the limits of two speeds, and once without pins."""
    reasons = []
    spec = json.loads((ROOT / "vplan/spec.json").read_text(encoding="utf-8"))
    modes = [row for row in spec["items"] if row["section"] == "5.3" and row["kind"] == "row"
             and row["header"][0] == "Mode register"]
    # With seed 1 the first request is a read. No writes need draining in this case.
    reasons += [f"one read: {reason}" for reason in counted(work, "d0_one_read", [*PINS, "-DBURSTS=1", "--seed=1"])]
    for table, pins in ((1600, 1), (2400, 1), (2400, 0)):
        name = f"d0_pins_{table}_{pins}"
        found = counted(work, name, [*PINS, f"-DTABLE={table}", f"-DPINS={pins}", "--seed=1"])
        if pins:
            log = (work / f"{name}.log").read_text(encoding="utf-8")
            periods = re.findall(r"^D0_TCK_PS (\S+)$", log, re.MULTILINE)
            period = 1250 if table == 1600 else 833
            if periods != [str(period)]:
                found.append(f"expected CK period {period} ps, got {periods}")
            words = {row["cells"][0]: int(row["cells"][row["header"].index(f"DDR4-{table}")], 0) for row in modes}
            expected = [(str(i), f"{words[f'MR{i}']:04x}") for i in (3, 6, 5, 4, 2, 1, 0)]
            observed = re.findall(r"^D0_MRS (\S+) (\S+)$", log, re.MULTILINE)
            if observed != expected:
                found.append(f"expected MRS {expected}, got {observed}")
            beats = re.findall(r"^D0_WRITE_BEATS (\d+)$", log, re.MULTILINE)
            if len(beats) != 1 or int(beats[0]) == 0:
                found.append("no write beats counted at the DRAM")
        reasons += [f"DDR4-{table}, {'with' if pins else 'without'} pins: {reason}" for reason in found]
    return reasons


LIMIT_LABELS = tuple(f"cp_{name}_{phase}" for name in (*limit_covers.LIMITS, *limit_covers.BANK) for phase in range(4))
# Commands that wait for one limit alone, with the last sums that the registers can give and the first ones that they cannot
LIMIT_EDGES = tuple(f"TWTR_L - TWTR_S = {apart}" for apart in (14, -14, 15, -15)) + tuple(f"CWL + 4 + TWR = {total}" for total in (55, 56))


def _limit_run(work: Path, name: str, seed: int, episodes: int) -> tuple[list[str], tuple[int, ...], Counter[str]]:
    """One run of mc_limit_covers: what is wrong, how often each label has to count, and the edges that the commands tried."""
    made = {"limits": limit_covers.rank(seed, episodes), "bank": limit_covers.bank(seed, 3 * episodes)}
    for block, lines in made.items():
        (work / f"{name}.{block}").write_text("\n".join(lines.text) + "\n", encoding="utf-8")
    coverage = work / f"{name}.json"
    reasons = counted(work, name, ["rtl/mc_bank.sv", "rtl/mc_limits.sv", f"{MC}/tb_mc_limit_covers.sv", f"--coverage={coverage}",
                                   *(f"+{block}={work / f'{name}.{block}'}" for block in made)], limit="100ms")
    wanted = made["limits"].wanted + made["bank"].wanted
    tried = made["limits"].tried + made["bank"].tried
    vector = tuple(wanted[label] for label in LIMIT_LABELS)
    if not coverage.is_file():
        return [*reasons, "there is no coverage"], vector, tried
    counts = {item["name"].rpartition(".")[2]: item["successes"] for item in json.loads(coverage.read_text(encoding="utf-8"))["directives"]
              if item["name"].rpartition(".")[2].startswith("cp_")}
    wrong = [f"LIMIT_LABEL: {label} counts {counts.get(label, 0)} times, and {wanted[label]} commands wait for this limit alone in this phase"
             for label in sorted({*counts, *LIMIT_LABELS}) if counts.get(label, 0) != wanted[label]]
    with open(work / f"{name}.log", "a", encoding="utf-8") as log:      # mutate.py looks for the reports there
        log.writelines(f"{MC}/tb_mc_limit_covers.sv: error: {reason}\n" for reason in wrong)
    return [*reasons, *wrong], vector, tried


def mc_limit_covers(work: Path) -> list[str]:
    """The covers of mc_limits and mc_bank count when their limit alone holds a command back, and at no other time.

    The bench compares the limits in each cycle, and the coverage shows what each label counted. Two labels that count equally often in
    every run could stand for each other, and nobody would see it. So the counts of all labels have to differ."""
    reasons, vectors, tried = [], [], Counter[str]()
    for number, seed in enumerate((1, 2, 3)):
        said, vector, edges = _limit_run(work, "mc_limit_covers" if number == 0 else f"mc_limit_covers_{number}", seed, 140)
        reasons += [f"seed {seed}: {reason}" for reason in said]
        vectors.append(vector)
        tried += edges
    same: dict[tuple[int, ...], list[str]] = {}
    for label, counts in zip(LIMIT_LABELS, zip(*vectors)):
        same.setdefault(counts, []).append(label)
    reasons += [f"{' and '.join(labels)} count equally often in every run" for labels in same.values() if len(labels) > 1]
    reasons += [f"no command waits for {label} alone" for label, counts in zip(LIMIT_LABELS, zip(*vectors)) if 0 in counts]
    return reasons + [f"no command waits for one limit alone with {edge}" for edge in LIMIT_EDGES if not tried[edge]]


def d0_pages(work: Path) -> list[str]:
    """Trial 2: each way to hold the content of the DRAM gives back what was written."""
    return [f"form {form}: {reason}" for form in range(6)
            for reason in counted(work, f"d0_pages_{form}", [f"{TRIALS}/pages.sv", f"-DFORM={form}", "-DWORDS=20000", "-DSPREAD=64"])]


def d0_two_clocks(work: Path) -> list[str]:
    """Trial 3: assertions from CK to DQS, and two planted bugs that they have to name. kirimasim takes two clocks from 0.7.4 on."""
    reasons = []
    for table in (1600, 2400):
        args = [*PINS, f"-DTABLE={table}", "-DTWO_CLOCKS", "--seed=1"]
        name = f"d0_two_clocks_{table}"
        reasons += [f"DDR4-{table}: {reason}" for reason in counted(work, name, args)]
        for plant, label in ((1, "ap_read_strobe"), (2, "ap_write_strobe")):
            code, log, result = simulate(work, f"{name}_plant_{plant}", [*args, f"-DPLANT={plant}"])
            reasons += [f"DDR4-{table} planted bug {plant}: {reason}" for reason in finished(code, result)]
            named = set(re.findall(r"error: (ap_\w+):", log))
            if named != {label}:
                reasons.append(f"DDR4-{table} planted bug {plant}: expected {label} alone, got {sorted(named)}")
            # Bad data can follow a late strobe. Extra responses and other errors are unexpected.
            errors = re.findall(r"(?:^|: )((?:error|fatal): .*)", log, re.MULTILINE)
            unexpected = [e for e in errors if not re.match(rf"error: ({label}:|read [0-9a-fxz]+, wanted [0-9a-fxz]+\b)", e, re.I)]
            if unexpected:
                reasons.append(f"DDR4-{table} planted bug {plant}: {unexpected[0]}")
    return reasons


def d0_gaps(work: Path) -> list[str]:
    """The three gaps of the record. From kirimasim 0.7.5 on, the examples of the gaps 1 and 3 run and check their results. Gap 2 is
    refused. If it goes, that is reported too, so that the record can change."""
    reasons = []
    for name in ("gap_strobe_clock", "gap_page_array"):
        reasons += [f"{name}: {reason}" for reason in counted(work, f"d0_{name}", [f"{TRIALS}/{name}.sv"])]
    name, message = "gap_property_delay", "cannot reference local variable 'due'"
    code, log, _ = simulate(work, f"d0_{name}", [f"{TRIALS}/{name}.sv"])
    if code != 2 or message not in log:
        reasons.append(f"{name}: expected the exit code 2 and {message!r}, got the exit code {code}")
    return reasons


SIMS: dict[str, Callable[[Path], list[str]]] = {
    "regs_limits": regs_limits,
    "mc_map": _block("mc_map", ("mc_map",)),
    "mc_waits": _block("mc_waits", ("mc_bank", "mc_limits")),
    "mc_limit_covers": mc_limit_covers,
    "mc_refresh": _block("mc_refresh", ("mc_refresh",)),
    "mc_queue": _block("mc_queue", ("mc_queue",), "-GQDEPTH=8", "-GQDEPTH=4", "-GQDEPTH=16"),
    "mc_errlog": _block("mc_errlog", ("mc_errlog",)),
    "mc_checks": lambda work: counted(work, "mc_checks", [f"{MC}/mc_check_pkg.sv", f"{MC}/tb_mc_checks.sv", "--seed=1"]),
    # The longest sums of CWL, 4 and another limit, any legal limits, those of DDR4-1600 and DDR4-2400, and few requests
    "ddr_mc_rand": _design("ddr_mc_rand", "--seed=16 +SPEED=0 +SUMS=1 +BURSTS=100", "--seed=1 +SPEED=0 +MAX_PASS=2", "--seed=2 +SPEED=0", "--seed=3", "--seed=4 +SPEED=2400",
                           "--seed=21 +SPEED=0 +RATE=2 +BURSTS=300 +MAX_PASS=4 +POSTPONE=7"),
    # One case after the other: commands of software, counters, interrupts, the turn of the read bursts, and resets
    "ddr_mc_edges": _design("ddr_mc_edges", *(f"--seed=1 +PART={part}" for part in range(5)), bench="tb_ddr_mc_edges"),
    # Bursts of up to 256 beats, other depths of the queue, a slow PHY with a slow manager, and many requests to few lines.
    # The sixth run sends almost everything to one line. Only then does the scoreboard see requests that change places.
    # In the seventh run write data comes slowly, so that a write without all of its data must not hold a refresh back. In the
    # next two TRFC changes while the block is idle. In the last two, single beats go to 16 lines, so that the order of the reads
    # and that of the writes meet often.
    "ddr_mc_shapes": _design("ddr_mc_shapes", "--seed=3 +SPEED=0 +BURSTS=60 +LONGEST=256 +SPREAD=64", "--seed=1 -GQDEPTH=4 +SPEED=0 +BURSTS=200",
                             "--seed=2 -GQDEPTH=16 +SPEED=0 +BURSTS=200", "--seed=4 +SPEED=0 +BURSTS=150 +READY=15 +DELAY=60",
                             "--seed=5 +SPEED=0 +BURSTS=200 +SPREAD=2 +LONGEST=3 +REFUSED=20",
                             "--seed=5 +SPEED=0 +BURSTS=200 +SPREAD=1 +LONGEST=2",
                             "--seed=6 +SPEED=0 +BURSTS=40 +WRITES=80 +DATA=3",
                             "--seed=7 +SPEED=0 +BURSTS=60 +TRFC=64 +TRFC_NEXT=300", "--seed=8 +SPEED=0 +BURSTS=60 +TRFC=300 +TRFC_NEXT=64",
                             *(f"--seed={seed} +SPEED=0 +SPREAD=1 +LONGEST=1 +BURSTS=600 +WRITES=50 +MAX_PASS=16 +REFUSED=0" for seed in (10, 11))),
    # A disable and an enable at once, so that the limits have to hold over both. Then a duty to refresh that a disable leaves
    "ddr_mc_again": _design("ddr_mc_again", "--seed=1 +AGAIN=150", "--seed=2 +AGAIN=150", "--seed=1 +DUTY=1"),
    "ddr_mc_perf": _design("ddr_mc_perf", "+PERF --seed=1", "+PERF --seed=2"),
    "d0_pins": d0_pins, "d0_pages": d0_pages, "d0_two_clocks": d0_two_clocks, "d0_gaps": d0_gaps}
