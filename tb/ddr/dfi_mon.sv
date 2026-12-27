// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Reads the four phases of each cycle at the PHY interface and gives them as slots, phase 0 first (section 2.4 of the
// specification). Cycle k has the slots 4 * k to 4 * k + 3, counted from the first rising edge of clk.
//
// It reads the signals as a register does, at the rising edge of clk, so what drives them has to use <=. Before the first
// edge in reset the outputs of the block are not specified (section 3), and the monitor gives nothing.
module dfi_mon (dfi_if dfi, ddr_cmd_if out);
  timeunit 1ns; timeprecision 1ps;
  import ddr_rules_pkg::*;

  longint cycle = 0;
  bit     after_reset = 1'b0;

  // The outputs of the block stand still from the middle of the cycle to its end (2.4). Every bit that changes in this half is
  // kept until the end, so a pulse counts too
  typedef struct packed {
    logic         reset_n, cke;
    logic [3:0]   cs_n, act_n, bg, wr, rd;
    logic [7:0]   ba;
    logic [67:0]  a;
    logic [127:0] data;
    logic [15:0]  mask;
  } outputs_t;
  outputs_t outputs, last, moved = '0;
  longint   middle = 0;

  assign outputs = {dfi.phy_reset_n, dfi.phy_cke, dfi.phy_cs_n, dfi.phy_act_n, dfi.phy_bg, dfi.phy_wrdata_en, dfi.phy_rddata_en,
                    dfi.phy_ba, dfi.phy_a, dfi.phy_wrdata, dfi.phy_wrdata_mask};
  always @(negedge dfi.clk) middle = longint'($realtime * 1000.0);
  always @(outputs) begin
    if (dfi.clk === 1'b0 && longint'($realtime * 1000.0) > middle)
      for (int k = 0; k < $bits(outputs_t); k++) if (outputs[k] !== last[k]) moved[k] = 1'b1;
    last = outputs;
  end

  always @(posedge dfi.clk) begin
    automatic longint now = longint'($realtime * 1000.0);
    automatic slot_t  s;
    if (after_reset) begin
      out.pins_are(dfi.phy_reset_n, dfi.phy_cke, now);
      for (int p = 0; p < 4; p++) begin
        s = decode(1'b1, dfi.phy_cs_n[p], dfi.phy_act_n[p], dfi.phy_bg[p], dfi.phy_ba[2*p +: 2], dfi.phy_a[17*p +: 17]);
        s.slot = 64'(4 * cycle + p); s.at_ps = 64'(now);
        s.reset_n = dfi.phy_reset_n; s.cke = dfi.phy_cke;
        s.wrdata_en = dfi.phy_wrdata_en[p]; s.rddata_en = dfi.phy_rddata_en[p]; s.mask = dfi.phy_wrdata_mask[4*p +: 4];
        s.line = p == 0 ? dfi.phy_rddata_valid : 1'b0;
        // Without a command its code means nothing, and without a data slot its data
        s.moved[MOVED_SIGNAL] = moved.cs_n[p] | moved.wr[p] | moved.rd[p] | (p == 0 && (moved.reset_n | moved.cke));
        s.moved[MOVED_CODE] = s.cs_n !== 1'b1 && {moved.act_n[p], moved.bg[p], moved.ba[2*p +: 2], moved.a[17*p +: 17]} != '0;
        s.moved[MOVED_DATA] = s.wrdata_en !== 1'b0 && {moved.data[32*p +: 32], moved.mask[4*p +: 4]} != '0;
        out.put(s);
      end
    end
    if (dfi.rst_n === 1'b0) after_reset = 1'b1;
    cycle++;
    moved = '0;
  end
endmodule
