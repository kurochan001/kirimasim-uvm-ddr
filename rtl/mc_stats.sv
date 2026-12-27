// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The statistics counters (section 5.10 of the specification)

module mc_stats (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        clear,
  input  logic        rd,
  input  logic        wr,
  input  logic        act,
  input  logic        refresh,
  input  logic        busy,
  output logic [31:0] rd_count,
  output logic [31:0] wr_count,
  output logic [31:0] act_count,
  output logic [31:0] refresh_count,
  output logic [31:0] busy_count
);

  always_ff @(posedge clk) begin
    if (!rst_n || clear) begin
      rd_count      <= 32'd0;
      wr_count      <= 32'd0;
      act_count     <= 32'd0;
      refresh_count <= 32'd0;
      busy_count    <= 32'd0;
    end else begin
      rd_count      <= rd_count + 32'(rd);
      wr_count      <= wr_count + 32'(wr);
      act_count     <= act_count + 32'(act);
      refresh_count <= refresh_count + 32'(refresh);
      busy_count    <= busy_count + 32'(busy);
    end
  end

  // Properties -------------------------------------------------------------------------------------

  // They hold from any state on, so the formal checkers need no reset and no way to large numbers
  ap_reset: assert property (@(posedge clk) !rst_n |=> {rd_count, wr_count, act_count, refresh_count, busy_count} == 160'd0);
  ap_clear: assert property (@(posedge clk) rst_n && clear |=> !rst_n || {rd_count, wr_count, act_count, refresh_count, busy_count} == 160'd0);
  ap_rd: assert property (@(posedge clk) rst_n && !clear |=> !rst_n || rd_count == $past(rd_count) + 32'($past(rd)));
  ap_wr: assert property (@(posedge clk) rst_n && !clear |=> !rst_n || wr_count == $past(wr_count) + 32'($past(wr)));
  ap_act: assert property (@(posedge clk) rst_n && !clear |=> !rst_n || act_count == $past(act_count) + 32'($past(act)));
  ap_refresh: assert property (@(posedge clk) rst_n && !clear |=> !rst_n || refresh_count == $past(refresh_count) + 32'($past(refresh)));
  ap_busy: assert property (@(posedge clk) rst_n && !clear |=> !rst_n || busy_count == $past(busy_count) + 32'($past(busy)));

  // An event that a clear in the same cycle loses, and the step from the largest number to 0
  cp_lost: cover property (@(posedge clk) rst_n && clear && rd && busy);
  cp_wrap: cover property (@(posedge clk) rst_n && !clear && rd && rd_count == 32'hffff_ffff);
endmodule
