// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Reads the four phases of each cycle at the PHY interface and gives them as slots, phase 0 first (section 2.4 of the
// specification). Cycle k has the slots 4 * k to 4 * k + 3, counted from the first rising edge of clk.
//
// It reads the signals as a register does, at the rising edge of clk, so what drives them has to use <=. Before the first
// edge in reset the outputs of the block are not specified (section 3), and the monitor gives nothing.
module dfi_mon (dfi_if dfi, ddr_cmd_if out);
  timeunit 1ps; timeprecision 1ps;                 // so $time is a whole number of ps. A real number of ns has no room for one after 4400 s
  import ddr_pkg::*;
  import ddr_rules_pkg::*;

  longint cycle = 0;
  bit     after_reset = 1'b0;

  // The outputs of the block stand still from the middle of the cycle to its end (2.4). Where the middle was is known at the next
  // rising edge, so the monitor keeps every value until then, with the time from which on it stood. Compared with the value just
  // before the middle, each later one counts, so a pulse does too, and a change exactly in the middle comes too late. Of the values
  // within one moment only the last one is kept: a pulse without a width is none
  typedef struct packed {
    logic         reset_n, cke;
    logic [3:0]   cs_n, act_n, bg, wr, rd;
    logic [7:0]   ba;
    logic [67:0]  a;
    logic [127:0] data;
    logic [15:0]  mask;
  } outputs_t;
  typedef struct { longint from; outputs_t value; } stood_t;
  outputs_t outputs, moved = '0;
  bit [3:0] vague = '0;                            // the phases whose code had an X or Z in this half
  stood_t   stood[$];
  longint   edge_before = 0;

  assign outputs = {dfi.phy_reset_n, dfi.phy_cke, dfi.phy_cs_n, dfi.phy_act_n, dfi.phy_bg, dfi.phy_wrdata_en, dfi.phy_rddata_en,
                    dfi.phy_ba, dfi.phy_a, dfi.phy_wrdata, dfi.phy_wrdata_mask};
  always @(outputs) begin
    automatic stood_t v;
    v.from = longint'($time); v.value = outputs;
    if (stood.size() > 0 && stood[$].from == v.from) void'(stood.pop_back());
    stood.push_back(v);
  end

  function automatic void second_half(longint now);
    automatic outputs_t first = 'x;
    automatic bit       more = 1'b1;
    moved = '0; vague = '0;
    while (more && stood.size() > 0 && stood[0].from < now) begin
      more = stood.size() > 1 && stood[1].from < now;
      if (2 * stood[0].from < edge_before + now) begin
        first = stood[0].value;
        if (!more || 2 * stood[1].from >= edge_before + now) unknown(first);  // it stands in the middle
      end
      else begin
        unknown(stood[0].value);
        if (stood[0].value !== first) for (int k = 0; k < $bits(outputs_t); k++) if (stood[0].value[k] !== first[k]) moved[k] = 1'b1;
      end
      if (more) void'(stood.pop_front());          // the value that goes on into the next cycle stays
    end
    edge_before = now;
  endfunction

  // With a command each bit of its code is 0 or 1, also a bit that may change because the table leaves it open (2.4)
  function automatic void unknown(outputs_t v);
    for (int p = 0; p < 4; p++) if ((^{v.act_n[p], v.bg[p], v.ba[2*p +: 2], v.a[17*p +: 17]}) === 1'bx) vague[p] = 1'b1;
  endfunction

  // The bits of BG, BA and A that the table of section 2.4 specifies for a command. The others have a value, but no meaning
  function automatic logic [19:0] specified(command_e c);
    case (c)
      PRECHARGE:           return {3'b111, 17'h1c400};
      PRECHARGE_ALL, ZQCL: return {3'b000, 17'h1c400};
      REFRESH:             return {3'b000, 17'h1c000};
      default:             return '1;
    endcase
  endfunction

  always @(posedge dfi.clk) begin
    automatic longint now = longint'($time);
    automatic slot_t  s;
    second_half(now);
    if (after_reset) begin
      out.pins_are(dfi.phy_reset_n, dfi.phy_cke, now);
      for (int p = 0; p < 4; p++) begin
        s = decode(1'b1, dfi.phy_cs_n[p], dfi.phy_act_n[p], dfi.phy_bg[p], dfi.phy_ba[2*p +: 2], dfi.phy_a[17*p +: 17]);
        if (s.cs_n !== 1'b1 && vague[p]) s.known = 1'b0;
        s.slot = 64'(4 * cycle + p); s.at_ps = 64'(now);
        s.reset_n = dfi.phy_reset_n; s.cke = dfi.phy_cke;
        s.wrdata_en = dfi.phy_wrdata_en[p]; s.rddata_en = dfi.phy_rddata_en[p]; s.mask = dfi.phy_wrdata_mask[4*p +: 4];
        s.line = p == 0 ? dfi.phy_rddata_valid : 1'b0;
        // Without a command its code means nothing, without a data slot its data, and with a command the bits that the table leaves open
        s.moved[MOVED_SIGNAL] = moved.cs_n[p] | moved.wr[p] | moved.rd[p] | (p == 0 && (moved.reset_n | moved.cke));
        s.moved[MOVED_CODE] = s.cs_n !== 1'b1 && (moved.act_n[p] || ({moved.bg[p], moved.ba[2*p +: 2], moved.a[17*p +: 17]} & specified(s.cmd)) != '0);
        s.moved[MOVED_DATA] = s.wrdata_en !== 1'b0 && {moved.data[32*p +: 32], moved.mask[4*p +: 4]} != '0;
        out.put(s);
      end
    end
    if (dfi.rst_n === 1'b0) after_reset = 1'b1;
    cycle++;
  end
endmodule
