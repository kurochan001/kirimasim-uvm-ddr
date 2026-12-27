// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Four slots in each cycle of clk on one side, the pins of the DRAM on the other. For the trials of step D0.
// The pins change at the falling edge of ck, half a clock before the DRAM samples them.
module trial_phy import trial_pkg::*; #(parameter int TCK = 1250) (
    input  logic         ck,
    input  slot_t        slot [4],
    input  logic         reset_n, cke,
    input  logic [3:0]   wr_en, rd_en,
    input  logic [127:0] wr_data,
    input  logic [15:0]  wr_mask,
    output logic         rd_valid,
    output logic [127:0] rd_data,
    output logic         pin_reset_n, pin_cke, pin_cs_n, pin_act_n, pin_bg,
    output logic [1:0]   pin_ba, pin_dm_n,
    output logic [16:0]  pin_a,
    inout  wire  [15:0]  dq,
    inout  wire  [1:0]   dqs_t, dqs_c
);
  timeunit 1ps; timeprecision 1ps;
  localparam int QUARTER = TCK / 4, HALF = TCK / 2;

  slot_t        now [4];
  logic [3:0]   w, r;
  logic [127:0] data;
  logic [15:0]  mask;
  int           p = 0;                            // the slot within the cycle. ck begins at 0, so its first edge starts slot 1
  bit           w_before = 0;
  bit           r_now = 0, r_before = 0;          // this slot, and the one before it, bring read data
  int           pair = 3;                         // which quarter of a burst this slot has
  logic [127:0] word = 'x, full_word;
  logic         strobe, full = 0;
  logic [15:0]  dq_o = 'z;
  logic         dqs_o = 'z;
  assign dq = dq_o;
  assign dqs_t = {2{dqs_o}}, dqs_c = {2{dqs_o === 1'bz ? 1'bz : ~dqs_o}};
  initial {pin_reset_n, pin_cke, pin_cs_n, pin_act_n, pin_bg, pin_ba, pin_a, pin_dm_n} = {4'b0011, 20'd0, 2'b11};

  always @(negedge ck) begin
    automatic bit w_now, w_next;
    p = (p + 1) % 4;
    // Use the new p before any write delays. A separate process on this same edge
    // could see either the old or the new p and deliver the same read twice.
    if (p == 3) begin
      rd_valid <= full; rd_data <= full_word; full = 0;
    end
    if (p == 0) begin                             // the values of the cycle that ends here
      now = slot; w = wr_en; r = rd_en; data = wr_data; mask = wr_mask;
      pin_reset_n <= reset_n; pin_cke <= cke;
    end
    {pin_cs_n, pin_act_n, pin_bg, pin_ba, pin_a} <= now[p];
    w_now = w[p]; w_next = p == 3 ? wr_en[0] : w[p + 1];
    r_before = r_now; r_now = r[p];
    if (r_now) pair = (pair + 1) % 4;
    if (w_before) dqs_o <= 1'b0;                  // the falling edge that ends the slot before
    if (w_now || w_next || w_before) begin
      w_before = w_now;
      #(QUARTER);
      dq_o <= w_now ? data[32*p +: 16] : 'z;
      pin_dm_n <= w_now ? ~mask[4*p +: 2] : 2'b11;
      #(HALF - QUARTER);
      dqs_o <= w_now ? 1'b1 : w_next ? 1'b0 : 1'bz;   // an edge, the preamble, or the end of the postamble
      #(QUARTER);
      if (w_now) begin dq_o <= data[32*p + 16 +: 16]; pin_dm_n <= ~mask[4*p + 2 +: 2]; end
    end
  end

  // Reads: the DRAM changes DQ and DQS together, so the strobe is delayed by a quarter of a clock. An edge counts
  // only where rd_en expects one. A burst of another latency therefore leaves X behind, or the words of its neighbour.
  always @(dqs_t[0]) strobe <= #(QUARTER) dqs_t[0];
  always @(strobe) begin
    if (strobe === 1'b1 && r_now) word[32*pair +: 16] = dq;
    if (strobe === 1'b0 && r_before) word[32*(r_now ? (pair + 3) % 4 : pair) + 16 +: 16] = dq;
  end
  always @(posedge ck) if (r_before && (r_now ? pair == 0 : pair == 3)) begin   // the burst before is complete
    full = 1;
    full_word = word;
    word[127:32] = 'x;
    if (!r_now) word[31:0] = 'x;
  end
  initial {rd_valid, rd_data} = '0;
endmodule
