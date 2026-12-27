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
endmodule
