# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""kirimasim for tools/replay.py of kirimasim-formal-native, which knows its messages up to 0.7.4 alone.

When a concurrent assertion without an action fails, kirimasim up to 0.7.4 names the instance, `[kf_tb.dut @ 15000ps]`. From
0.7.5 on it names the assertion too, `[kf_tb.dut.ap_order @ 15000ps]`, and the tool takes this for another place. So this
script runs the simulator with the arguments that it gets, and takes the label out of such a message of 0.7.5 or later.

The message names a line and no statement. An action such as `assume (x)`, or a second check on the line, fails with the same
line as the assertion. So a message about a line with `assert property` counts only where the assertion has a label, has no
action, and shares its lines with nothing but covers without an action. Every other one ends the run with the code REFUSED,
and the tool confirms nothing. The messages of the simulator stay in the file ORIGINAL. All else goes on as it is, and the
tool judges the line, the instance, the time and the waveform as before.

The tool takes one executable file as the simulator, so `launcher` writes one that starts this script. The variable
REPLAY_KIRIMASIM names the real simulator.
"""

import json
import os
import re
import shlex
import subprocess
import sys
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
LIMIT = 55       # seconds. The tool stops this script after 60, and the simulator would go on alone
REFUSED = 125    # the tool goes on after 0 and 1 alone
ORIGINAL = "simulator_messages.txt"


class Ambiguous(Exception):
    """A failure that may be that of another check than the assertion of its line."""


def launcher(path: Path) -> Path:
    """An executable file at `path` that starts this script with its arguments."""
    path.write_text(f'#!/bin/sh\nexec {shlex.quote(sys.executable)} {shlex.quote(str(Path(__file__).resolve()))} "$@"\n', encoding="utf-8")
    path.chmod(0o755)
    return path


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


def as_before(line: str, source: str, version: tuple[int, ...]) -> str:
    """The message as kirimasim 0.7.4 writes it."""
    match = FAILED.fullmatch(line)
    lines = plain(source).split("\n")
    if not match or not 1 <= int(match[2]) <= len(lines) or not PROPERTY.search(lines[int(match[2]) - 1]):
        return line
    label = label_alone(source, int(match[2]))
    if label is None:
        raise Ambiguous(f"line {match[2]} of design.sv has more than a labelled assertion without an action: {line}")
    if version < NAMES_LABEL:
        return line
    if not match[3].endswith("." + label):
        raise Ambiguous(f"the message does not name the assertion {label} of its line: {line}")
    return match[1] + match[3].removesuffix("." + label) + match[4]


def version_of(arguments: list[str]) -> tuple[int, ...]:
    """The version that the simulator wrote into its result file."""
    path = next((word.partition("=")[2] for word in arguments if word.startswith("--result=")), "")
    try:
        found = re.match(r"(\d+)\.(\d+)\.(\d+)", json.loads(Path(path).read_text(encoding="utf-8"))["tool"]["version"])
    except (OSError, ValueError, KeyError, TypeError):
        found = None
    if not found:
        raise Ambiguous("no result file names the version of the simulator")
    return tuple(int(part) for part in found.groups())


def main() -> int:
    arguments = sys.argv[1:]
    try:
        run = subprocess.run([os.environ["REPLAY_KIRIMASIM"], *arguments], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                             errors="replace", timeout=LIMIT)
    except subprocess.TimeoutExpired:
        print(f"no end within {LIMIT} s", file=sys.stderr)
        return 124
    sys.stdout.write(run.stdout)
    Path(ORIGINAL).write_text(run.stderr, encoding="utf-8")
    said = run.stderr.splitlines()
    try:
        if any(FAILED.fullmatch(line) for line in said):
            version, source = version_of(arguments), Path("design.sv").read_text(encoding="utf-8", errors="replace")
            said = [as_before(line, source, version) for line in said]
    except (Ambiguous, OSError) as error:
        print(run.stderr, end="", file=sys.stderr)
        print(f"replay_sim.py: {error}", file=sys.stderr)
        return REFUSED
    print("".join(line + "\n" for line in said), end="", file=sys.stderr)
    return run.returncode if run.returncode >= 0 else 128 - run.returncode     # a crash is no 0 and no 1


if __name__ == "__main__":
    sys.exit(main())
