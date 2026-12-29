// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The place of a line in the DRAM (section 5.4 of the specification).
//
// line has the bits 29 to 4 of the address, and col the bits 9 to 3 of the column. The logic has no
// state. clk and rst_n are for the properties alone.

module mc_map (
  input  logic        clk,
  input  logic        rst_n,
  input  logic [1:0]  mode,
  input  logic [29:4] line,
  output logic        bg,
  output logic [1:0]  ba,
  output logic [15:0] row,
  output logic [6:0]  col
);

  assign row = line[29:14];
  assign ba  = mode == 2'd2 ? line[13:12] ^ line[15:14] : line[13:12];
  assign bg  = mode == 2'd0 ? line[11] : mode == 2'd1 ? line[4] : line[4] ^ line[16];
  assign col = mode == 2'd0 ? line[10:4] : line[11:5];

  // Properties -------------------------------------------------------------------------------------

  // One line is kept with its place, and every later line is compared with it. The choice of the kept
  // line is free, so this covers each pair of lines.
  logic        kept_q;
  logic [1:0]  mode_q;
  logic [29:4] line_q;
  logic [25:0] place_q;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      kept_q  <= 1'b0;
      mode_q  <= 2'd0;
      line_q  <= '0;
      place_q <= '0;
    end else begin
      kept_q  <= 1'b1;
      mode_q  <= mode;
      line_q  <= line;
      place_q <= {row, ba, bg, col};
    end
  end

  am_mode: assume property (@(posedge clk) rst_n |-> mode <= 2'd2);

  ap_unique: assert property (@(posedge clk) rst_n && kept_q && mode == mode_q && line != line_q |-> {row, ba, bg, col} != place_q);

  // The table of the specification, one row for each map, with the bits of the address by name
  ap_map0: assert property (@(posedge clk) rst_n && mode == 2'd0 |-> {row, ba, bg, col} == line);
  ap_map1: assert property (@(posedge clk) rst_n && mode == 2'd1 |-> {row, ba, col, bg} == line);
  ap_map2: assert property (@(posedge clk) rst_n && mode == 2'd2 |-> {row, ba ^ row[1:0], col, bg ^ row[2]} == line);

  cp_other_bank: cover property (@(posedge clk) rst_n && kept_q && mode == 2'd2 && mode_q == 2'd2 && line != line_q && line[13:12] == line_q[13:12] && {ba, bg} != place_q[9:7]);
  cp_same_row: cover property (@(posedge clk) rst_n && kept_q && mode == mode_q && line != line_q && {row, ba, bg} == place_q[25:7]);

  // Two lines that differ in the lowest bits of the row alone, which mode 2 puts into the bank too
  logic low_row;
  assign low_row = kept_q && mode == mode_q && line[29:17] == line_q[29:17] && line[16:14] != line_q[16:14] && line[13:4] == line_q[13:4];
  cp_low_row_0: cover property (@(posedge clk) rst_n && low_row && mode == 2'd0);
  cp_low_row_1: cover property (@(posedge clk) rst_n && low_row && mode == 2'd1);
  cp_low_row_2: cover property (@(posedge clk) rst_n && low_row && mode == 2'd2);

  logic started_q = 1'b0;
  always_ff @(posedge clk) started_q <= 1'b1;
  am_reset: assume property (@(posedge clk) !started_q |-> !rst_n);
endmodule
