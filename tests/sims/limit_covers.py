# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Random legal commands for mc_limits and mc_bank, and which cover each of them has to hit.

The deadlines come from the history of the commands and from the settings at the time of each one, as section 5.7 of the
specification counts them. Nothing here looks at the counts or the waits of the blocks. A command hits the cover of a
limit when this limit alone ends at its slot, and every other one before it. After a change of the settings that follows
a command, mc_limits counts nothing for 256 cycles.

The blocks take the sums of CWL, 4 and another limit as they come, also those that no value of the registers gives. Some of the
settings have such a sum. Commands have to keep them all the same, but no cover may count.

Each line for the testbench has the values of one cycle and, at its end, the limit whose cover has to count, or 0.
"""

from __future__ import annotations

import random
from collections import Counter

LIMITS = ("trrd_s", "trrd_l", "tfaw", "trfc", "tccd_s", "tccd_l", "trtw", "twtr_s", "twtr_l")
BANK = ("trcd", "trc", "trp", "tras", "trtp", "twr")
Settings = dict[str, int]


def _pick(rng: random.Random, low: int, high: int) -> int:
    """Often an end of the range, where a count could mix up a limit with no command at all."""
    return rng.choice([low, high, rng.randint(low, high), rng.randint(low, min(high, low + 6))])


def _deadline(rng: random.Random, deadlines: list[tuple[int, str]], cycle: int, often: float) -> tuple[int, list[str]]:
    """A slot at the last deadline or after it, and the limits that end there."""
    slot = max([slot for slot, _ in deadlines] + [4 * cycle]) + (0 if rng.random() < often else rng.choice([1, 1, 2, 3, 4, 5, 9]))
    return slot, [name for end, name in deadlines if end == slot]


class _Lines:
    """The lines for the testbench, and how often each cover has to count."""

    def __init__(self, names: tuple[str, ...]) -> None:
        self.names, self.text, self.wanted = names, [], Counter[str]()
        self.tried = Counter[str]()    # how often a command waited for one limit alone, with sums at the edge of what the registers can give

    @property
    def cycle(self) -> int:
        return len(self.text)

    def add(self, values: list[int], hit: str = "", phase: int = 0) -> None:
        self.text.append(" ".join(str(value) for value in [*values, self.names.index(hit) + 1 if hit else 0]))
        if hit:
            self.wanted[f"cp_{hit}_{phase}"] += 1


def write_to_read_possible(short: int, long: int) -> bool:
    """Both sums have the same CWL, from 9 to 20, and each a TWTR from 1 to 15 (section 4.3)."""
    return any(1 <= short - cwl - 4 <= 15 and 1 <= long - cwl - 4 <= 15 for cwl in range(9, 21))


def write_to_precharge_possible(total: int) -> bool:
    """CWL from 9 to 20, 4, and a TWR from 8 to 31 (section 4.3)."""
    return any(8 <= total - cwl - 4 <= 31 for cwl in range(9, 21))


def _rank_deadlines(kind: str, group: int, history: list[tuple[str, int, int, Settings]]) -> list[tuple[int, str]]:
    ends = []
    acts = [(slot, now) for was, _, slot, now in history if was == "A"]
    for was, its_group, slot, now in history:
        same = its_group == group
        if was == "F":
            ends.append((slot + now["trfc"], "trfc"))
        elif kind == "A" and was == "A":
            ends.append((slot + now["trrd_l" if same else "trrd_s"], "trrd_l" if same else "trrd_s"))
        elif kind == was and kind in "RW":
            ends.append((slot + (now["tccd_l"] if same else 4), "tccd_l" if same else "tccd_s"))
        elif kind == "R" and was == "W":
            ends.append((slot + now["twtr_l" if same else "twtr_s"], "twtr_l" if same else "twtr_s"))
        elif kind == "W" and was == "R":
            ends.append((slot + now["trtw"], "trtw"))
    if kind == "A":
        ends += [(slot + now["tfaw"], "tfaw") for slot, now in acts[:-3]]
    return ends


def rank(seed: int, episodes: int) -> _Lines:
    """mc_limits: ACTIVATE, READ, WRITE and REFRESH, with changes of the settings while the block does not run."""
    rng, out = random.Random(seed), _Lines(LIMITS)

    def sums() -> tuple[int, int]:
        """Mostly possible ones. The edges are a difference of 14, which the registers can give, and of 15, which they cannot."""
        if rng.random() < 0.3:
            low = rng.randint(14, 24)
            pair = low, min(39, low + rng.choice([14, 14, 15, 15, rng.randint(16, 25)]))
            return pair if rng.random() < 0.5 else pair[::-1]
        cwl = _pick(rng, 9, 20)
        return cwl + 4 + _pick(rng, 1, 15), cwl + 4 + _pick(rng, 1, 15)

    def settings() -> Settings:
        short, long = sums()
        return {"trrd_s": _pick(rng, 4, 15), "trrd_l": _pick(rng, 4, 15), "tfaw": _pick(rng, 16, 63), "tccd_l": _pick(rng, 4, 15), "trtw": _pick(rng, 4, 31),
                "twtr_s": short, "twtr_l": long,
                "trfc": rng.choice([64, 1023, rng.randint(64, 90), rng.randint(64, 1023)])}

    def cycle(rst_n: int, run: int, kind: str = "", group: int = 0, phase: int = 0, hit: str = "") -> None:
        out.add([rst_n, run, *now.values(), int(kind == "A"), int(kind == "R"), int(kind == "W"), int(kind == "F"), group, phase], hit, phase)

    for _ in range(episodes):
        now, history, silent_until, used = settings(), [], -1, False
        cycle(0, 0)
        cycle(0, 0)
        for part in range(rng.randint(1, 3)):
            if part:  # the block stops when the last REFRESH is over. The new settings come in an idle cycle, or with the next run
                while any(kind == "F" and slot + its["trfc"] > 4 * out.cycle for kind, _, slot, its in history):
                    cycle(1, 1)
                idle = rng.randint(1, 3)
                change = rng.randint(1, idle)
                for number in range(idle + 1):
                    if number == change:
                        new = now if rng.random() < 0.2 else settings()    # a write of the same values is no change
                        if new != now:
                            silent_until = out.cycle + 255 if used else silent_until
                            now, used = new, False
                    if number < idle:
                        cycle(1, 0)
            kinds = rng.choice(["ARW", "AAAA", "RW", "RRW", "ARWF", "AF"])
            for _ in range(rng.randint(5, 40)):
                kind, group = rng.choice(kinds), rng.randint(0, 1)
                slot, ending = _deadline(rng, _rank_deadlines(kind, group, history), out.cycle, 0.7)
                while out.cycle < slot // 4:
                    cycle(1, 1)
                # After a REFRESH no row is open, so only an ACTIVATE has a cover for TRFC
                alone = len(ending) == 1 and out.cycle > silent_until and (kind == "A" or ending != ["trfc"])
                if alone:
                    out.tried[f"TWTR_L - TWTR_S = {now['twtr_l'] - now['twtr_s']}"] += 1
                    alone = write_to_read_possible(now["twtr_s"], now["twtr_l"])
                cycle(1, 1, kind, group, slot % 4, ending[0] if alone else "")
                history, used = [*history, (kind, group, slot, now)][-60:], True
    return out


def bank(seed: int, episodes: int) -> _Lines:
    """mc_bank: ACTIVATE, READ, WRITE and PRECHARGE of one bank. New settings come while the block does not run, and it forgets the old commands."""
    rng, out = random.Random(seed), _Lines(BANK)
    after = {"A": {"A": "trc", "P": "trp"}, "R": {"A": "trcd"}, "W": {"A": "trcd"}, "P": {"A": "tras", "R": "trtp", "W": "twr"}}

    def cycle(rst_n: int, run: int, kind: str = "", phase: int = 0, hit: str = "") -> None:
        out.add([rst_n, run, *now.values(), int(kind == "A"), int(kind == "R"), int(kind == "W"), int(kind == "P"), phase], hit, phase)

    for number in range(episodes):
        now = {"trcd": _pick(rng, 4, 31), "trp": _pick(rng, 4, 31), "tras": _pick(rng, 16, 63), "trtp": _pick(rng, 4, 15), "trc": _pick(rng, 20, 127), "twr": rng.choice([_pick(rng, 21, 55), _pick(rng, 21, 55), 55, 56, rng.randint(56, 63)])}
        history: list[tuple[str, int]] = []
        is_open = False
        for _ in range(2):
            cycle(0, 0)
        for _ in range(rng.randint(6, 40)):
            kind = rng.choice("RWP") if is_open else "A"
            slot, ending = _deadline(rng, [(slot + now[after[kind][was]], after[kind][was]) for was, slot in history if was in after[kind]], out.cycle, 0.75)
            while out.cycle < slot // 4:
                cycle(1, 1)
            alone = len(ending) == 1
            if alone:
                out.tried[f"CWL + 4 + TWR = {now['twr']}"] += 1
                alone = write_to_precharge_possible(now["twr"])
            cycle(1, 1, kind, slot % 4, ending[0] if alone else "")
            history.append((kind, slot))
            is_open = kind == "A" or is_open and kind != "P"
    return out
