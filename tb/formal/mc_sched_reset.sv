// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The scheduler from a reset on, for the formal checkers alone. The target mc_sched starts in any sound state, and that
// is the proof. A counterexample from there cannot be replayed, because the replay cannot set the registers of the queue
// inside. From a reset it can. So this target says less about the scheduler, and shows more of a bug.
//
// The inputs are free but for the contract of mc_sched, which blocks.toml names. The limits have the order of the
// ports of mc_sched, and the outputs stay inside.

module mc_sched_reset (
  input  logic         clk,
  input  logic         rst_n,
  input  logic         run,
  input  logic [7:0]   max_pass,
  input  logic         req,
  input  logic         req_write,
  input  logic [2:0]   req_bank,
  input  logic [15:0]  req_row,
  input  logic [6:0]   req_col,
  input  logic [3:0]   req_slot,
  input  logic [7:0]   bank_open,
  input  logic [127:0] bank_row,
  input  logic [55:0]  bank_act_wait,
  input  logic [39:0]  bank_col_wait,
  input  logic [47:0]  bank_pre_wait,
  input  logic [5:0]   act_wait0,
  input  logic [5:0]   act_wait1,
  input  logic [5:0]   rd_wait0,
  input  logic [5:0]   rd_wait1,
  input  logic [4:0]   wr_wait0,
  input  logic [4:0]   wr_wait1,
  input  logic [9:0]   refresh_wait,
  input  logic         want,
  input  logic         urgent,
  input  logic         close
);

  logic        req_ready, waiting, rested, act, col, col_write, pre, pre_all, refresh;
  logic [2:0]  act_bank, col_bank, pre_bank;
  logic [15:0] act_row;
  logic [6:0]  col_col;
  logic [3:0]  col_slot;
  logic [1:0]  act_phase, col_phase, pre_phase, refresh_phase;

  mc_sched u_dut (.*);

  logic started_q = 1'b0;
  always_ff @(posedge clk) started_q <= 1'b1;
  am_reset: assume property (@(posedge clk) !started_q |-> !rst_n);
endmodule
