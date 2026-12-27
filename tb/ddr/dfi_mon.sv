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
        out.put(s);
      end
    end
    if (dfi.rst_n === 1'b0) after_reset = 1'b1;
    cycle++;
  end
endmodule
