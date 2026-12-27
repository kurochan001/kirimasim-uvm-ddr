// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Trial 1 of step D0: the pins of a DRAM with a real pattern of commands. TABLE chooses the limits: 1600 or 2400.
// With PINS = 0 a memory answers in the slots, without pins, to see what the pins cost. PLANT = 1 writes a read latency
// into the DRAM that is one clock too long, and PLANT = 2 sends the write data one clock too late.
`ifndef BURSTS
  `define BURSTS 2000
`endif
`ifndef TABLE
  `define TABLE 1600
`endif
`ifndef PINS
  `define PINS 1
`endif
`ifndef PLANT
  `define PLANT 0
`endif
module tb import trial_pkg::*; #(parameter int BURSTS = `BURSTS, TABLE = `TABLE, PINS = `PINS, PLANT = `PLANT);
  timeunit 1ps; timeprecision 1ps;
  localparam bit FAST = TABLE == 2400;
  localparam int TCK = FAST ? 833 : 1250;
  localparam int LOW_PS = TCK / 2, HIGH_PS = TCK - LOW_PS;
  localparam int CL = FAST ? 17 : 11, CWL = FAST ? 12 : 9;

  logic ck = 0, clk = 0;
  initial forever begin
    ck = 0; clk = 1; #(LOW_PS) ck = 1; #(HIGH_PS) ck = 0; #(LOW_PS) ck = 1; #(HIGH_PS);
    ck = 0; clk = 0; #(LOW_PS) ck = 1; #(HIGH_PS) ck = 0; #(LOW_PS) ck = 1; #(HIGH_PS);
  end

  slot_t        slot [4];
  logic         reset_n, cke, rd_valid, done;
  logic [3:0]   wr_en, rd_en;
  logic [127:0] wr_data, rd_data;
  logic [15:0]  wr_mask;

  trial_source #(.CL(CL), .CWL(CWL), .TRCD(FAST ? 17 : 11), .TRP(FAST ? 17 : 11), .TRAS(FAST ? 39 : 28), .TRRD_S(FAST ? 7 : 5), .TRRD_L(FAST ? 8 : 6),
                 .TFAW(FAST ? 36 : 28), .TCCD_L(FAST ? 6 : 5), .TWTR_S(FAST ? 3 : 2), .TWTR_L(FAST ? 9 : 6), .TWR(FAST ? 18 : 12), .TRTP(FAST ? 9 : 6),
                 .TRTW(CL - CWL + 6), .TRFC(FAST ? 421 : 280), .TREFI(FAST ? 9360 : 6240), .BURSTS(BURSTS),
                 .LATE(PLANT == 2), .CL_CODE(PLANT == 1 ? (FAST ? 4'b1000 : 4'b0011) : FAST ? 4'b1101 : 4'b0010), .CWL_CODE(FAST ? 3'b011 : 3'b000), .TCCD_CODE(FAST ? 3'b010 : 3'b001)) u_source (.*);

  if (PINS) begin : g_pins
    logic        pin_reset_n, pin_cke, pin_cs_n, pin_act_n, pin_bg;
    logic [1:0]  pin_ba, pin_dm_n;
    logic [16:0] pin_a;
    wire  [15:0] dq;
    wire  [1:0]  dqs_t, dqs_c;
    trial_phy #(.TCK(TCK)) u_phy (.*);
    trial_dram u_dram (.ck, .reset_n(pin_reset_n), .cke(pin_cke), .cs_n(pin_cs_n), .act_n(pin_act_n), .bg(pin_bg), .ba(pin_ba), .dm_n(pin_dm_n), .a(pin_a), .dq, .dqs_t, .dqs_c);
    // Record what arrived at the device, including bits the small model does not use.
    initial begin
      time first_edge;
      @(posedge ck) first_edge = $time;
      @(posedge ck) $display("D0_TCK_PS %0d", $time - first_edge);
    end
    always @(posedge ck) if (pin_reset_n && pin_cke && !pin_cs_n && pin_act_n && pin_a[16:14] == MRS)
      $display("D0_MRS %0d %h", {pin_bg, pin_ba}, pin_a[13:0]);
    // Sample after the last data slot and before the next rising edge ends the test.
    always @(negedge clk) if (done && PLANT == 0) begin
      $display("D0_WRITE_BEATS %0d", u_dram.write_beats);
      if (u_dram.write_beats != 8 * u_source.writes)
        $error("received %0d write beats, expected %0d", u_dram.write_beats, 8 * u_source.writes);
    end
`ifdef TWO_CLOCKS
    trial_rules #(.CWL(CWL), .CL(CL), .TCK(TCK)) u_rules (.ck, .cs_n(pin_cs_n), .act_n(pin_act_n), .a(pin_a), .dqs_t(dqs_t[0]));
`endif
    // Two drivers at one time would give X on a bus that somebody drives
    always @(posedge ck) if ($isunknown(dqs_t) && dqs_t !== 2'bzz) $error("DQS is %b", dqs_t);
  end else begin : g_slots
    // Each slot in turn, with the latencies of the parameters
    typedef logic [127:0][127:0] line_t;
    line_t        pages [bit [18:0]];
    logic [15:0]  row [8];
    logic [127:0] answers [$];
    int           due [$], n = 0;
    bit [25:0]    places [$];
    int           beat = 0;
    always @(posedge clk) begin
      for (int p = 0; p < 4; p++) begin
        automatic bit [2:0] bank = {slot[p].bg, slot[p].ba};
        automatic bit [18:0] page = {bank, row[bank]};
        if (!slot[p].cs_n && !slot[p].act_n) row[bank] = slot[p].a[15:0];
        else if (!slot[p].cs_n && slot[p].a[16:14] == WR) begin
          places.push_back({page, slot[p].a[9:3]});
        end else if (!slot[p].cs_n && slot[p].a[16:14] == RD) begin
          if (pages.exists(page)) answers.push_back(pages[page][slot[p].a[9:3]]);
          else answers.push_back(128'bx);
          due.push_back(n + CL / 4 + 3);
        end
        if (wr_en[p]) begin
          for (int b = 0; b < 4; b++) if (!wr_mask[4*p + b]) pages[places[0][25:7]][places[0][6:0]][32*beat + 8*b +: 8] = wr_data[32*p + 8*b +: 8];
          beat = (beat + 1) % 4;
          if (beat == 0) void'(places.pop_front());
        end
      end
      n++;
      rd_valid <= 0;
      if (due.size() > 0 && due[0] <= n) begin rd_valid <= 1; rd_data <= answers.pop_front(); void'(due.pop_front()); end
    end
    initial {rd_valid, rd_data} = '0;
  end

  always @(posedge clk) if (done) begin
    $display("RATE %0d bursts in %0d slots: %0d writes, %0d reads, %0d refreshes", BURSTS, u_source.s, u_source.writes, u_source.reads, u_source.refreshes);
    $display("KNOWN %0d of %0d bytes had been written before they were read", u_source.known, 16 * u_source.checks);
    $display("CHECKS %0d", u_source.checks);
    $finish;
  end
endmodule
