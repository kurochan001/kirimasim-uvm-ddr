# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""What one run reported, and whether this is what the patch of a planted bug names.

mutate.py judges with it, and the benches with several runs end them by the same rule. Only what a simulation said counts: a run that
did not get as far has no report, and neither the arguments of a run nor what the harness says about its end is one.
"""

from __future__ import annotations

import re
from pathlib import Path
from typing import Any

import sim
import verdict

UVM_MESSAGE = re.compile(r"UVM_(?:ERROR|FATAL) .*? @ \d+: \S+ (\[\S+\] .*)")   # the ID and the text


def simulated(result: Any) -> bool:
    """The result file says that the design was built and the simulation began."""
    return isinstance(result, dict) and result.get("stage") == "simulation"


def reported(log: str, root: Path) -> set[str]:
    """What the log says went wrong: the labels of failed properties, and the messages."""
    messages = {line.split(": error: ", 1)[1] for line in log.splitlines() if ": error: " in line}
    return messages | {found[1] for line in log.splitlines() if (found := UVM_MESSAGE.match(line))} | sim.labels_at_places(log, root)


def of_run(log: str, result: Any, root: Path, seed: str = "") -> set[str]:
    """The reports of one run. A self-test also provokes some, so with parts only what a part did not announce counts, and what is
    missing from a part that went to its end."""
    if not simulated(result):
        return set()
    faults = verdict.part_faults(log)
    return reported(log, root) if faults is None else {f"{seed and f'seed {seed}: '}{fault}" for fault in faults if fault.ended}


def names(expects: str, report: str) -> bool:
    """A name at either end of the text has to be whole: ap_trc is not ap_trcd. A report that did not come is another finding than one
    that came."""
    text = (r"(?<!\w)" if re.match(r"\w", expects) else "") + re.escape(expects) + (r"(?!\w)" if re.search(r"\w$", expects) else "")
    return re.search(text, report) is not None and (": missing " not in report or "missing " in expects)
