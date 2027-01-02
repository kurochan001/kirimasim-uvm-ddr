# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Prove that nothing reaches some points of the RTL that no run of D6 reached (docs/notes/d6-unreached.md).

    python3 docs/notes/d6-unreached/prove.py --out work/unreached

Each proof adds properties to a copy of a block, and asks kirimasim-formal-native for an induction over all its states. Beside each proof
stand controls: the same question with a wrong limit, or without an assumption, has to fail. So a proof that holds for no reason is seen.
"""
import argparse
import json
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts"))
import formal  # noqa: E402

LATER = """
  logic px_q = 1'b0;                                   // 1 from the second sample on
  always_ff @(posedge clk) px_q <= 1'b1;
"""

# The place 7 of the queue: nothing stands behind it, so nothing passes it
QUEUE = LATER + """
  logic px_ok;
  assign px_ok = passed_q[8*(QDEPTH-{behind}) +: 8] == 8'd0;
  am_px: assume property (@(posedge clk) !px_q |-> !rst_n || px_ok);
  ap_px: assert property (@(posedge clk) rst_n && px_q |-> px_ok);
"""

# The slots of the data. am_cl has the ranges of section 4.3, which ddr_mc_regs enforces
DFI = LATER + """
  am_cl: assume property (@(posedge clk) cl >= 5'd{least} && cl <= 5'd24 && cwl >= 5'd9 && cwl <= 5'd{most});
  logic px_ok;
  assign px_ok = !wr_valid_q[5] && rest_data_q[127:96] == 32'd0 && rest_strb_q[15:12] == 4'd0;
  am_px: assume property (@(posedge clk) !px_q |-> !rst_n || px_ok);
  ap_px: assert property (@(posedge clk) rst_n && px_q |-> px_ok);
  ap_new: assert property (@(posedge clk) rst_n && px_q |-> !wr_new[0] && !wr_new[5] && !rd_new[0]);
"""

# The FIFO of the read bursts that wait to be cut. A burst that waits has one of 8 places, and so has the one that is being cut. When none is
# being cut, the FIFO hands its word on at once. px_ok says this, and what has to hold beside it
AXI = LATER + """
  am_reset: assume property (@(posedge clk) px_q == rst_n);        // one reset at the start
  logic [2:0] px_id [8];
  logic [7:0] px_left [8], px_in;
  logic [9:0] px_lines [8];
  logic [3:0] px_busy;
  logic       px_ok;
  always_comb begin
    px_busy = 4'd0;
    for (int n = 0; n < 8; n++) begin
      px_id[n]    = px_words[37*n+34 +: 3];
      px_left[n]  = px_words[37*n +: 8];
      px_in[n]    = 4'(n) < cut_count;
      px_lines[n] = (10'(rb_beats_q[n]) + 10'(rb_high_q[n]) + 10'd1) >> 1;
      px_busy     = px_busy + 4'(rb_busy_q[n]);
    end
    px_ok = px_sane && cut_count <= 4'd{most} && (cut_q || cut_count <= 4'd1) && rd_count_q == px_busy + 4'(rvalid && rlast) && rd_count_q <= 4'd8;
    for (int n = 0; n < 8; n++) begin
      if (rb_busy_q[n] && (rb_beats_q[n] == 9'd0 || rb_beats_q[n] > 9'd256)) px_ok = 1'b0;
      // a burst that waits has no line yet, and all of its lines are still to be asked for
      if (px_in[n] && !(rb_busy_q[px_id[n]] && rb_resp_q[px_id[n]] == OKAY && rb_held_q[px_id[n]] == '0 && 10'(px_left[n]) == px_lines[px_id[n]])) px_ok = 1'b0;
      if (px_in[n] && cut_q && px_id[n] == cut_burst_q) px_ok = 1'b0;
      for (int k = 0; k < n; k++) if (px_in[n] && px_in[k] && px_id[n] == px_id[k]) px_ok = 1'b0;
    end
    if (cut_q && !(rb_busy_q[cut_burst_q] && rb_resp_q[cut_burst_q] == OKAY && cut_left_q != 8'd0
        && 10'(rb_held_q[cut_burst_q]) + 10'(cut_left_q) == px_lines[cut_burst_q])) px_ok = 1'b0;
  end
  {places}
  ap_ok: assert property (@(posedge clk) rst_n && px_q |-> px_ok);
  ap_cut: assert property (@(posedge clk) rst_n && px_q |-> !cut_full && !cut_count[3]);
"""


# There are 16 places for lines, so the count of those that a burst holds never comes near the end of its 5 bits
PLACES = "am_places: assume property (@(posedge clk) rst_n && rd_go |-> rb_held_q[cut_burst_q] != 5'd31);"


def changed(text: str, old: str, new: str) -> str:
    if text.count(old) != 1:
        raise SystemExit(f"the source has changed, so the proof has to change too: {old!r}")
    return text.replace(old, new)


def with_properties(text: str, properties: str) -> str:
    return text[:text.rindex("endmodule")] + properties + "endmodule\n"


def axi() -> str:
    """mc_axi with its FIFO. The copy of the FIFO shows its words and whether its pointers fit. The properties of both stay out: some need other blocks."""
    fifo, block = (ROOT / "rtl/common/sync_fifo.sv").read_text(encoding="utf-8"), (ROOT / "rtl/mc_axi.sv").read_text(encoding="utf-8")
    fifo = changed(fifo, "  output logic             full\n);", "  output logic             full,\n  output logic [WIDTH*DEPTH-1:0] words,\n  output logic sane\n);")
    fifo = changed(fifo, "  assign count   = count_q;\n", "  assign count   = count_q;\n  assign sane    = AW'(count_q) == AW'(wptr_q - rptr_q);\n"
                   "  always_comb for (int i = 0; i < DEPTH; i++) words[WIDTH*i +: WIDTH] = mem[AW'(rptr_q + AW'(i))];\n")
    block = changed(block, ".full(cut_full)", ".full(cut_full), .words(px_words), .sane(px_sane)")
    block = changed(block, ".full(sent_full)", ".full(sent_full), .words(), .sane()")
    block = changed(block, "  sync_fifo #(.WIDTH(37)", "  logic [37*8-1:0] px_words;\n  logic px_sane;\n  sync_fifo #(.WIDTH(37)")
    return re.sub(r"(?m)^  (a[pm]|cp)_\w+: (assert|assume|cover) property \((?:.|\n)*?;\n", "", fifo + block)


def questions() -> list[tuple[str, str, int, tuple[str, ...], bool, str]]:
    queue, dfi, block = (ROOT / "rtl/mc_queue.sv").read_text(encoding="utf-8"), (ROOT / "rtl/mc_dfi.sv").read_text(encoding="utf-8"), axi()

    def fill(text: str, **values: int | str) -> str:
        for name, value in values.items():
            text = text.replace("{" + name + "}", str(value))
        return text
    return [("queue_place_7", "mc_queue", 2, ("ap_px",), True, with_properties(queue, fill(QUEUE, behind=1))),
            ("queue_place_6", "mc_queue", 2, ("ap_px",), False, with_properties(queue, fill(QUEUE, behind=2))),
            ("dfi_slots", "mc_dfi", 2, ("ap_px", "ap_new"), True, with_properties(dfi, fill(DFI, least=9, most=20))),
            ("dfi_cwl_21", "mc_dfi", 2, ("ap_new",), False, with_properties(dfi, fill(DFI, least=9, most=21))),
            ("dfi_cl_7", "mc_dfi", 2, ("ap_new",), False, with_properties(dfi, fill(DFI, least=7, most=20))),
            ("axi_fifo", "mc_axi", 1, ("ap_ok", "ap_cut"), True, with_properties(block, fill(AXI, most=7, places=PLACES))),
            ("axi_fifo_of_six", "mc_axi", 1, ("ap_ok",), False, with_properties(block, fill(AXI, most=6, places=PLACES))),
            ("axi_no_places", "mc_axi", 1, ("ap_ok",), False, with_properties(block, fill(AXI, most=7, places="")))]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path, required=True, help="a new directory")
    out = parser.parse_args().out
    out.mkdir(parents=True)
    checker = formal.find("native")

    def ask(question: tuple[str, str, int, tuple[str, ...], bool, str]) -> bool:
        name, top, k, labels, holds, text = question
        (out / f"{name}.sv").write_text(text, encoding="utf-8")
        command = [str(checker), *(word for label in labels for word in ("--k-induct", label)), top, str(k), str(out / f"{name}.sv"), str(out / name),
                   "--query-timeout-ms", "100000", "--total-timeout-s", "110"]
        done = subprocess.run(command, capture_output=True, text=True, timeout=150)
        report = out / name / "k-induction.json"
        data = json.loads(report.read_text(encoding="utf-8")) if report.is_file() else {}
        status = data.get("status", f"no report, exit code {done.returncode}: {(done.stderr or done.stdout).strip()[:200]}")
        # A proof counts only with a legal path of any length: assumptions that contradict each other would prove everything
        good = status == "ALL_UNSAT" and data["legal_paths"]["status"] == "ENDLESS" if holds else status in ("BASE_FAILED", "STEP_SAT")
        print(f"{'pass' if good else 'FAIL'}  {name:<16} {', '.join(labels)}: {'proved' if holds and good else 'fails, as it has to' if good else status}", flush=True)
        return good

    with ThreadPoolExecutor(max_workers=4) as pool:
        return 0 if all(list(pool.map(ask, questions()))) else 1


if __name__ == "__main__":
    sys.exit(main())
