# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Reject ambiguous simulator messages after a successful native replay.

The native tool checks the instance, label, time and waveform for each simulator version.
A line shared with an action, a macro or another check can still hide the source of a failure.
Keep this extra check for the joined designs without changing the simulator's output.
"""

import json
import re
from pathlib import Path

from joined import HIDDEN

# A name such as \ok);// ends at the next space, and nothing in it is a bracket or a comment
HIDDEN_OR_ESCAPED = re.compile(rf"{HIDDEN.pattern}|\\\S+", re.DOTALL)
FAILED = re.compile(r"((?:.*/)?design\.sv:(\d+):(?:\d+:)? error: Assertion failed \[)(\S+)( @ \d+ps\])")
PROPERTY = re.compile(r"\bassert\s+property\b")
ALONE = re.compile(r"[ \t]*(\w+)\s*:\s*assert\s+property\s*(?=\()")
COVER = re.compile(r"[ \t]*(?:\w+\s*:\s*)?cover\s+property\s*(?=\()")
HIDES = re.compile(r"`|\b(?:assert|assume|cover|expect|restrict)\b")
NAMES_LABEL = (0, 7, 5)     # the first version with the label in the message


class Ambiguous(Exception):
    """A failure that may be that of another check than the assertion of its line."""


def plain(source: str) -> str:
    """The source with spaces in place of comments, strings and macros, and with x for each character of an escaped name."""
    return HIDDEN_OR_ESCAPED.sub(lambda match: re.sub(r"[^\n]", "x" if match[0].startswith("\\") else " ", match[0]), source)


def end_of(text: str, place: int) -> int | None:
    """Where the property statement ends whose parenthesis is at `place`, or None if it has an action, a macro or another check."""
    depth, begin = 0, place
    while place < len(text):
        depth += {"(": 1, ")": -1}.get(text[place], 0)
        place += 1
        if depth == 0:
            break
    close = re.compile(r"\s*;").match(text, place)
    return close.end() if depth == 0 and close and not HIDES.search(text, begin, place) else None


def label_alone(source: str, line: int) -> str | None:
    """The label of the concurrent assertion that begins on the line, if it has no action and nothing else on its lines can fail.

    A cover without an action may follow, as scripts/joined.py writes one behind each contract."""
    text = plain(source)
    first = ALONE.match(text, sum(len(before) + 1 for before in text.split("\n")[:line - 1]))
    place = end_of(text, first.end()) if first else None
    while place is not None and (cover := COVER.match(text, place)):
        place = end_of(text, cover.end())
    return first[1] if first and place is not None and re.compile(r"[ \t\r]*(?:\n|\Z)").match(text, place) else None


def check_line(line: str, source: str, version: tuple[int, ...]) -> None:
    """An assertion without an action must be the only possible failure on its lines."""
    match = FAILED.fullmatch(line)
    lines = plain(source).split("\n")
    if not match or not 1 <= int(match[2]) <= len(lines) or not PROPERTY.search(lines[int(match[2]) - 1]):
        return
    label = label_alone(source, int(match[2]))
    if label is None:
        raise Ambiguous(f"line {match[2]} of design.sv has more than a labelled assertion without an action: {line}")
    if version < NAMES_LABEL:
        return
    if not match[3].endswith("." + label):
        raise Ambiguous(f"the message does not name the assertion {label} of its line: {line}")


def check(folder: Path) -> None:
    """Check the log of the attempt that the native tool verified."""
    if (folder / "without_time_0").is_dir():
        folder = folder / "without_time_0"
    log = (folder / "sim.log").read_text(encoding="utf-8")
    messages = [line for line in log.splitlines() if FAILED.fullmatch(line)]
    if not messages:
        return
    source = (folder / "design.sv").read_text(encoding="utf-8")
    try:
        found = re.match(r"(\d+)\.(\d+)\.(\d+)", json.loads((folder / "result.json").read_text(encoding="utf-8"))["tool"]["version"])
    except (ValueError, KeyError, TypeError):
        found = None
    if not found:
        raise Ambiguous("no result file names the version of the simulator")
    version = tuple(int(part) for part in found.groups())
    for line in messages:
        check_line(line, source, version)
