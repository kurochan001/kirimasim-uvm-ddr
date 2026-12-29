# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Random legal commands for mc_limits and mc_bank, and which cover each of them has to hit.

The deadlines come from the history of the commands and from the settings at the time of each one, as section 5.7 of the
specification counts them. Nothing here looks at the counts or the waits of the blocks. A command hits the cover of a
limit when this limit alone ends at its slot, and every other one before it. After a change of the settings that follows
a command, mc_limits counts nothing for 256 cycles.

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

    @property
    def cycle(self) -> int:
        return len(self.text)

    def add(self, values: list[int], hit: str = "", phase: int = 0) -> None:
        self.text.append(" ".join(str(value) for value in [*values, self.names.index(hit) + 1 if hit else 0]))
        if hit:
            self.wanted[f"cp_{hit}_{phase}"] += 1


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

    def settings() -> Settings:
        cwl = _pick(rng, 9, 20)
        return {"trrd_s": _pick(rng, 4, 15), "trrd_l": _pick(rng, 4, 15), "tfaw": _pick(rng, 16, 63), "tccd_l": _pick(rng, 4, 15), "trtw": _pick(rng, 4, 31),
                "twtr_s": cwl + 4 + _pick(rng, 1, 15), "twtr_l": cwl + 4 + _pick(rng, 1, 15),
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
                        silent_until = out.cycle + 255 if used else silent_until
                        now, used = settings(), False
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
        now = {"trcd": _pick(rng, 4, 31), "trp": _pick(rng, 4, 31), "tras": _pick(rng, 16, 63), "trtp": _pick(rng, 4, 15), "trc": _pick(rng, 20, 127), "twr": _pick(rng, 21, 55)}
        history: list[tuple[str, int]] = []
        is_open = False
        for _ in range(2):
            cycle(0, 0)
        for _ in range(rng.randint(6, 40)):
            kind = rng.choice("RWP") if is_open else "A"
            slot, ending = _deadline(rng, [(slot + now[after[kind][was]], after[kind][was]) for was, slot in history if was in after[kind]], out.cycle, 0.75)
            while out.cycle < slot // 4:
                cycle(1, 1)
            cycle(1, 1, kind, slot % 4, ending[0] if len(ending) == 1 else "")
            history.append((kind, slot))
            is_open = kind == "A" or is_open and kind != "P"
    return out
