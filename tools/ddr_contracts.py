# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Check the contracts of blocks inside ddr_mc from reset, without rewriting properties.

    python3 tools/ddr_contracts.py --out work/contracts

This is a bounded experiment outside the sign-off targets. The AXI manager must
supply WLAST and the PHY must return data only when a read is outstanding.
Use --check-inputs to try the same design with these two assumptions removed.
"""

from __future__ import annotations

import argparse
import collections
import json
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

import assess  # noqa: E402
import formal  # noqa: E402
import replay  # noqa: E402
import toolchain  # noqa: E402
from toolchain import NotRun, ToolError  # noqa: E402

# The four reset assumptions force reset at the first sample. The other thirteen
# initial conditions allow reset or an internally consistent starting state.
INITIAL = ("u_regs.am_reset", "u_map.am_reset", "u_axi.u_cut.am_reset", "u_axi.u_sent.am_reset",
           "u_sched.u_queue.am_first", "u_sched.am_first", "u_limits.am_first", "u_refresh.am_first", "u_errlog.am_first",
           *(f"g_bank[{i}].u_bank.am_first" for i in range(8)))
INPUTS = ("u_axi.am_wlast", "u_axi.am_fill")
SCHEDULER = {f"u_sched.am_{label}" for label in ("run", "open", "row", "urgent", "want", "close", "kept")}


def check_report(report: dict, kept: tuple[str, ...], depth: int) -> bool:
    if (report["schema"], report["top"], report["depth"], report["backend"]) != ("kirimasim-formal/1", "ddr_mc", depth, "native"):
        raise ToolError("wrong report")
    if sorted(report["assumptions"]) != sorted(kept):
        raise ToolError("unexpected assumptions")
    checked = set(report["checked_assumptions"])
    if not SCHEDULER <= checked or checked.intersection(kept) or not set(INPUTS) <= checked.union(kept):
        raise ToolError("missing scheduler contracts or a contract also used as an assumption")
    properties = report["properties"]
    labels = {entry["id"] for entry in properties}
    if not checked <= labels or len(labels) != len(properties) or labels.intersection(report.get("skipped", [])):
        raise ToolError("a missing, skipped or duplicate goal")
    if not all(entry["kind"] == "assert" for entry in properties):
        raise ToolError("unexpected goal kind")
    print(f"{len(kept)} assumptions, {len(checked)} contracts checked, {len(properties)} assertions including contracts")
    print(dict(collections.Counter(entry["status"] for entry in properties)))
    for entry in properties:
        if entry["status"] != "BOUNDED_SAFE":
            print(entry["id"], entry["status"], entry["reason"], entry.get("sample", entry["checked_samples"]))
    return report["status"] == "BOUNDED_SAFE" and all(entry["status"] == "BOUNDED_SAFE" and entry["checked_samples"] == depth for entry in properties)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="new directory for the source and report")
    parser.add_argument("--depth", type=int, default=5)
    parser.add_argument("--seconds", type=int, default=150, help="total time for the checker")
    parser.add_argument("--replay", action="store_true", help="also try every counterexample in kirimasim")
    parser.add_argument("--check-inputs", action="store_true", help="check the AXI and PHY assumptions too (expect counterexamples)")
    args = parser.parse_args()
    if not 2 <= args.depth <= 256 or args.seconds < 1:
        parser.error("expected 2..256 samples and a positive time limit")
    native = formal.find("native")
    block = next(block for block in assess.read_blocks(ROOT / "docs/strategy/blocks.toml") if block["name"] == "ddr_mc")
    args.out.mkdir(parents=True)
    source = args.out / "design.sv"
    source.write_bytes(b"\n".join((ROOT / path).read_bytes() for path in block["sources"]))
    kept = INITIAL if args.check_inputs else INITIAL + INPUTS
    folder = args.out / "native"
    start = time.monotonic()
    done = subprocess.run([native, "--goals", "assert", "--check-assumptions-below-top", "--total-timeout-s", str(args.seconds),
                           *(f"--keep-assumption={name}" for name in kept), block["top"], str(args.depth), source, folder], timeout=args.seconds + 60)
    print(f"native {formal.version('native')}, {args.depth} samples, {time.monotonic() - start:.2f} s")
    path = folder / "report.json"
    report = json.loads(path.read_text(encoding="utf-8"))
    good = check_report(report, kept, args.depth)
    if args.replay:
        tool = toolchain.find_repository("kirimasim-formal-native")
        sim = toolchain.find_kirimasim()
        if not tool or not sim:
            raise NotRun("replay needs kirimasim and the native repository")
        for prop in report["properties"]:
            if prop["status"] == "FAILED":
                label = prop["id"]
                confirmed, detail = replay.replay(tool, sim, path, label, source, args.out / f"replay_{label}", block["reset"])
                print(label, "confirmed" if confirmed else "unconfirmed", detail)
    return 0 if good and done.returncode == 0 else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, TypeError, NotRun, ToolError, subprocess.TimeoutExpired) as error:
        sys.exit(f"no result: {error}")
