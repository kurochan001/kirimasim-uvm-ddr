// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Reads the pins of the DRAM at each rising edge of CK and gives one slot for each. A command needs CS_n at 0 and CKE at 1.
//
// The values are those just before the edge, so it does not matter whether a PHY changes the pins with the edge or between
// two edges. RESET_n and CKE are also followed without the clock, because it may stand still during the start. The first slot
// is that of the first edge at which RESET_n is known: before that the pins have no driver that has seen a reset.
//
// RESET_n works without the clock. When it falls at the edge itself, the reset comes first, and the command of this slot does not
// count (Q-25). The fall may come later in the same time step than the edge, so the monitor gives each slot 1 ps after its edge.
module pin_mon (ddr4_if pins, ddr_cmd_if out);
  timeunit 1ps; timeprecision 1ps;                 // so $time is a whole number of ps. A real number of ns has no room for one after 4400 s
  import ddr_rules_pkg::*;

  clocking cb @(posedge pins.ck_t);
    default input #1step;
    input ck_c = pins.ck_c, reset_n = pins.reset_n, cke = pins.cke, cs_n = pins.cs_n, act_n = pins.act_n;
    input bg = pins.bg, ba = pins.ba, a = pins.a, odt = pins.odt;
  endclocking

  always @(pins.reset_n or pins.cke) out.pins_are(pins.reset_n, pins.cke, longint'($time));

  longint slot = 0, edge_ps = -1, period = 0;
  bit     started = 1'b0;

  always @(cb) begin
    automatic longint now = longint'($time), length = now - edge_ps;
    automatic slot_t  s;
    // CK is regular as long as each period is that before it, within 2 %, and CK_c is the other half of the pair
    if (edge_ps < 0 || cb.ck_c !== 1'b1) begin out.ck_ps = 0; out.ck_clocks = 0; period = 0; end
    else if (length * 50 > period * 51 || length * 50 < period * 49) begin out.ck_ps = length; out.ck_clocks = 1; period = length; end
    else begin out.ck_ps += length; out.ck_clocks++; end
    edge_ps = now;
    if (cb.reset_n === 1'b0 || cb.reset_n === 1'b1) started = 1'b1;
    if (started) begin
      s = decode(cb.cke, cb.cs_n, cb.act_n, cb.bg, cb.ba, cb.a);
      s.reset_n = cb.reset_n; s.cke = cb.cke; s.odt = cb.odt;
      #1ps;
      if (out.reset_fell == now) begin s = decode(1'b0, 1'b1, 1'b1, 1'b0, 2'd0, 17'd0); s.reset_n = 1'b0; s.cke = 1'b0; s.odt = 1'b0; end
      s.slot = 64'(slot); s.at_ps = 64'(now);
      out.put(s);
    end
    slot++;
  end
endmodule
