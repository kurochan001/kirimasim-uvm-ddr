# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""kirimasim for tools/replay.py of kirimasim-formal-native, which knows its messages up to 0.7.4 alone.

When a concurrent assertion without an action fails, kirimasim up to 0.7.4 names the instance, `[kf_tb.dut @ 15000ps]`. From
0.7.5 on it names the assertion too, `[kf_tb.dut.ap_order @ 15000ps]`, and the tool takes this for another place. So this
script runs the simulator with the arguments that it gets, and takes the label out of such a message. It does so only where
the line of the source that the message names has this very label before its one `assert property`. Every other message goes on
as it is, and the tool judges all of them as before: the line, the instance, the time and the waveform.

The tool takes one executable file as the simulator, so `launcher` writes one that starts this script. The variable
REPLAY_KIRIMASIM names the real simulator.
"""

import os
import re
import shlex
import subprocess
import sys
from pathlib import Path

FAILED = re.compile(r"((?:.*/)?design\.sv:(\d+):(?:\d+:)? error: Assertion failed \[)(\S+)\.([^\s.]+)( @ \d+ps\])")
LIMIT = 55       # seconds. The tool stops this script after 60, and the simulator would go on alone


def launcher(path: Path) -> Path:
    """An executable file at `path` that starts this script with its arguments."""
    path.write_text(f'#!/bin/sh\nexec {shlex.quote(sys.executable)} {shlex.quote(str(Path(__file__).resolve()))} "$@"\n', encoding="utf-8")
    path.chmod(0o755)
    return path


def without_label(line: str, source: list[str]) -> str:
    """The message as kirimasim 0.7.4 writes it, if it is one of a labelled concurrent assertion."""
    match = FAILED.fullmatch(line)
    if not match or not 1 <= int(match[2]) <= len(source):
        return line
    statement = source[int(match[2]) - 1]
    if len(re.findall(r"\bassert\b", statement)) != 1 or not re.match(rf"\s*{re.escape(match[4])}\s*:\s*assert\s+property\b", statement):
        return line
    return match[1] + match[3] + match[5]


def main() -> int:
    try:
        run = subprocess.run([os.environ["REPLAY_KIRIMASIM"], *sys.argv[1:]], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                             errors="replace", timeout=LIMIT)
    except subprocess.TimeoutExpired:
        print(f"no end within {LIMIT} s", file=sys.stderr)
        return 124
    sys.stdout.write(run.stdout)
    source: list[str] = []
    if os.path.isfile("design.sv"):
        with open("design.sv", encoding="utf-8", errors="replace") as file:
            source = file.read().split("\n")
    for line in run.stderr.splitlines():
        print(without_label(line, source), file=sys.stderr)
    return run.returncode if run.returncode >= 0 else 128 - run.returncode     # a crash is no 0 and no 1


if __name__ == "__main__":
    sys.exit(main())
