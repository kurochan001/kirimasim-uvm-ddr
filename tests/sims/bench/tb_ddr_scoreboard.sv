// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The self-test of the scoreboard and of the performance monitor of ddr_mc. This testbench has no design. It plays the ports
// of the block to both, cycle by cycle, from a story that follows the specification. Then it plays the same story again for
// each fault, with that one fault in it. A line "PART <story>, <fault>: <IDs>" goes before each, and the simulation passes when
// each part reports the IDs that its line has, no more and no fewer.
//
// The stories keep the order of the commands and leave their distances to other tests: the scoreboard does not judge them.
module tb;
  import uvm_pkg::*;
  import axi4_pkg::*;
  import ddr_mc_ports_pkg::*;
  import ddr_mc_env_pkg::*;
  `include "uvm_macros.svh"

  // The ports of the cycles to come. A cycle without an entry is idle.
  class player extends uvm_object;
    ddr_mc_ports_t frames[int];
    string         fault;
    bit            tried;                              // the story has a place for this fault
    int            pins_from = -1, pins_to = 1000000;  // phy_reset_n and phy_cke are 1 in these cycles, -1 for never
    int            length;

    function new(string name = "player");
      super.new(name);
    endfunction

    // 1 in the part that has this fault
    function bit bad(string name);
      if (fault != name) return 1'b0;
      tried = 1'b1;
      return 1'b1;
    endfunction

    static function ddr_mc_ports_t idle();
      ddr_mc_ports_t p = '0;
      p.rst_n = 1'b1; p.pready = 1'b1; p.phy_cs_n = 4'hf; p.phy_act_n = 4'hf; p.rready = 1'b1; p.bready = 1'b1;
      return p;
    endfunction

    function void need(int at);
      if (!frames.exists(at)) frames[at] = idle();
      if (at >= length) length = at + 1;
    endfunction

    // APB: a transfer whose access phase is in cycle `at`
    function void apb(int at, bit write, bit [11:0] offset, bit [31:0] value, bit refused = 1'b0, bit [3:0] strb = 4'hf);
      need(at - 1); need(at);
      for (int c = at - 1; c <= at; c++) begin
        frames[c].psel = 1'b1; frames[c].pwrite = write; frames[c].paddr = offset;
        frames[c].pwdata = write ? value : 0; frames[c].pstrb = write ? strb : 0;
      end
      frames[at].penable = 1'b1; frames[at].pslverr = refused;
      if (!write) frames[at].prdata = value;
    endfunction

    // AXI4: one handshake in cycle `at`
    function void address(int at, bit write, bit [3:0] id, bit [31:0] addr, int beats, bit [2:0] size = 3, bit [1:0] burst = INCR);
      need(at);
      if (write) begin
        frames[at].awvalid = 1'b1; frames[at].awready = 1'b1; frames[at].awid = id; frames[at].awaddr = addr; frames[at].awlen = 8'(beats - 1); frames[at].awsize = size; frames[at].awburst = burst;
      end else begin
        frames[at].arvalid = 1'b1; frames[at].arready = 1'b1; frames[at].arid = id; frames[at].araddr = addr; frames[at].arlen = 8'(beats - 1); frames[at].arsize = size; frames[at].arburst = burst;
      end
    endfunction

    function void data(int at, bit [63:0] value, bit last, bit [7:0] strb = 8'hff);
      need(at);
      frames[at].wvalid = 1'b1; frames[at].wready = 1'b1; frames[at].wdata = value; frames[at].wstrb = strb; frames[at].wlast = last;
    endfunction

    function void response(int at, bit [3:0] id, bit [1:0] resp = OKAY);
      need(at);
      frames[at].bvalid = 1'b1; frames[at].bid = id; frames[at].bresp = resp;
    endfunction

    function void beat(int at, bit [3:0] id, bit [63:0] value, bit last, bit [1:0] resp = OKAY);
      need(at);
      frames[at].rvalid = 1'b1; frames[at].rid = id; frames[at].rdata = value; frames[at].rlast = last; frames[at].rresp = resp;
    endfunction

    // The PHY interface
    function void command(int at, int phase, ddr_pkg::command_e kind, bit [2:0] bank = 0, bit [16:0] a = 0);
      bit [16:0] code = a;
      need(at);
      case (kind)
        ddr_pkg::MRS:           code[16:14] = 3'd0;
        ddr_pkg::REFRESH:       code[16:14] = 3'd1;
        ddr_pkg::PRECHARGE:     code[16:14] = 3'd2;
        ddr_pkg::PRECHARGE_ALL: begin code[16:14] = 3'd2; code[10] = 1'b1; end
        ddr_pkg::WRITE:         code[16:10] = 7'b100_0100;
        ddr_pkg::READ:          code[16:10] = 7'b101_0100;
        ddr_pkg::ZQCL:          begin code[16:14] = 3'd6; code[10] = 1'b1; end
        default: ;
      endcase
      frames[at].phy_cs_n[phase] = 1'b0; frames[at].phy_act_n[phase] = kind != ddr_pkg::ACTIVATE;
      frames[at].phy_bg[phase] = bank[2]; frames[at].phy_ba[2*phase +: 2] = bank[1:0]; frames[at].phy_a[17*phase +: 17] = code;
    endfunction

    // The four slots of a line, from CWL (9) slots after its WRITE on
    function void line(int at, int phase, bit [127:0] value, bit [15:0] strb = 16'hffff);
      for (int part = 0; part < 4; part++) begin
        int slot = 4 * at + phase + 9 + part;
        need(slot / 4);
        frames[slot/4].phy_wrdata_en[slot%4] = 1'b1;
        frames[slot/4].phy_wrdata[32*(slot%4) +: 32] = value[32*part +: 32];
        frames[slot/4].phy_wrdata_mask[4*(slot%4) +: 4] = ~strb[4*part +: 4];
      end
    endfunction

    function void phy_returns(int at);
      need(at);
      frames[at].phy_rddata_valid = 1'b1;
    endfunction

    function void irq(int first, int last);
      for (int c = first; c <= last; c++) begin need(c); frames[c].irq = 1'b1; end
    endfunction
  endclass

  // What a line holds in the stories
  function automatic bit [127:0] word(int n);
    for (int k = 0; k < 16; k++) word[8*k +: 8] = 8'(16 * n + k + 1);
  endfunction

  // Story 1: the start in short, a command of software, one write and the read of it, a disable -------------------------------
  // Address 0x40 with the map 1 and the rows 2 is the column 0x20 of the row 0 in the group 0, or what place_of() says.

  function automatic void story_first(player p);
    place_t   a = place_of(2'd1, 32'h40), c = place_of(2'd1, 32'h50);
    bit [2:0] bank = {a.group, a.bank}, other = {c.group, c.bank};
    bit [16:0] column = {7'h0, a.column, 3'b000}, column_c = {7'h0, c.column, 3'b000};
    p.apb(3, 1'b1, R_PINS, 32'h3);
    p.pins_from = p.bad("pins late") ? 6 : 5;
    p.apb(5, 1'b0, R_ID, p.bad("wrong ID register") ? 32'hdd40_0101 : 32'hdd40_0100);
    p.apb(7, 1'b1, R_INT_ENABLE, p.bad("irq without its enable") ? 32'h0 : 32'h7);
    p.apb(9, 1'b1, R_LAT, 32'h0000_0908, !p.bad("CL below its range taken"));
    p.apb(11, 1'b1, p.bad("row that the memory lacks") ? R_MAP : R_SCHED, p.bad("row that the memory lacks") ? 32'h1 : 32'h10, p.bad("allowed write refused"));
    p.apb(13, 1'b1, R_SCHED, 32'h0000_0001, !p.bad("strobes taken"), 4'h7);
    p.apb(15, 1'b0, 12'h068, 32'h0, !p.bad("offset without a register taken"));
    // ZQCL with a wait of 6 cycles, two cycles after its write
    if (!p.bad("software command lost")) p.command(p.bad("software command late") ? 24 : p.bad("legal, software command in the fourth cycle") ? 23 : 21, p.bad("software command in phase 1") ? 1 : 0, p.bad("software command wrong") ? ddr_pkg::REFRESH : ddr_pkg::ZQCL,
      p.bad("software command to a bank") ? 3'd1 : 3'd0, 17'h0);
    p.apb(19, 1'b1, R_SW_CMD, 32'h0066_0400);
    p.apb(25, 1'b0, R_STATUS, p.bad("not busy with a software command") ? 32'h0 : 32'h1);
    p.apb(27, 1'b1, R_TIM0, 32'h061c_0b0b, !p.bad("setting taken while busy"));
    // The wait ends in the cycle 27, and BUSY may stay at 1 for 4 more cycles
    if (p.bad("legal, busy for 4 more cycles")) p.apb(31, 1'b0, R_STATUS, 32'h1);
    if (p.bad("busy for 5 more cycles")) p.apb(32, 1'b0, R_STATUS, 32'h1); else p.apb(33, 1'b0, R_STATUS, 32'h0);
    p.irq(p.fault == "legal, software command in the fourth cycle" ? 30 : 28, 35); p.apb(35, 1'b1, R_INT_STATUS, 32'h4);         // IDLE, because STATUS.BUSY fell
    p.apb(37, 1'b0, R_INT_STATUS, p.bad("IDLE not cleared") ? 32'h4 : 32'h0);
    p.apb(39, 1'b1, R_CTRL, 32'h1);
    p.apb(41, 1'b1, R_SCHED, 32'h2, !p.bad("setting taken while enabled"));

    // A write of two lines, 0x40 and 0x50. They stand in two groups. The byte 3 of the first one has no strobe
    p.address(42, 1'b1, 4'd1, 32'h40, 4);
    if (p.bad("write data before its address")) p.data(41, 0, 1'b0);
    p.data(43, word(1)[63:0], 1'b0, 8'hf7); p.data(44, word(1)[127:64], 1'b0); p.data(45, word(2)[63:0], 1'b0); p.data(46, word(2)[127:64], 1'b1);
    p.response(p.bad("response before the last beat") ? 45 : 48, p.bad("response with another ID") ? 4'd2 : 4'd1, p.bad("response is an error") ? SLVERR : OKAY);
    if (p.bad("two responses")) p.response(49, 4'd1);
    if (!p.bad("bank never opened")) p.command(47, p.bad("unknown command") ? 3 : 1, ddr_pkg::ACTIVATE, bank, p.bad("another row") ? 17'h1 : 17'(a.row));
    if (p.bad("unknown command")) p.frames[47].phy_a[17*3 + 16] = 1'b1;
    if (p.bad("own MRS")) p.command(47, 0, ddr_pkg::MRS);
    if (p.bad("row that the memory lacks")) p.frames[47].phy_a[17 + 14] = 1'b1;
    p.command(47, 2, ddr_pkg::ACTIVATE, other, 17'(c.row));
    if (p.bad("ACTIVATE of an open bank")) p.command(48, 0, ddr_pkg::ACTIVATE, other, 17'(c.row));
    if (p.bad("WRITE before its data")) begin p.command(44, 3, ddr_pkg::ACTIVATE, other, 17'(c.row)); p.frames[47].phy_cs_n[2] = 1'b1; p.command(45, 0, ddr_pkg::WRITE, other, column_c); end
    if (!p.bad("line never written")) p.command(50, 0, ddr_pkg::WRITE, bank, p.bad("another column") ? column ^ 17'h8 : column);
    p.line(50, 0, p.bad("wrong byte to the DRAM") ? word(1) ^ 128'h1 : word(1), p.bad("mask lost") ? 16'hffff : 16'hfff7);
    if (p.bad("written twice")) begin p.command(54, 0, ddr_pkg::WRITE, bank, column); p.line(54, 0, word(1), 16'hfff7); end
    if (!p.bad("WRITE before its data")) p.command(51, 0, ddr_pkg::WRITE, other, column_c);
    p.line(p.bad("WRITE before its data") ? 45 : 51, 0, word(2));

    // The first cycle with a new count is at most 3 cycles before the command, or after it. The two WRITE commands stand in the
    // cycles 50 and 51
    if (p.bad("legal, counted 3 cycles early")) p.apb(47, 1'b0, R_STAT_WR, 32'd1);
    if (p.bad("counted 4 cycles early")) p.apb(46, 1'b0, R_STAT_WR, 32'd1);
    if (p.bad("legal, counted 3 cycles late")) p.apb(52, 1'b0, R_STAT_WR, 32'd0);
    if (p.bad("counted 4 cycles late")) p.apb(53, 1'b0, R_STAT_WR, 32'd0);

    // The read of it, by two bursts with one ID and one with another ID
    p.address(60, 1'b0, 4'd3, 32'h40, 2);
    p.address(61, 1'b0, 4'd3, 32'h58, 1);
    if (p.bad("read data before its READ")) p.beat(62, 4'd3, word(1)[63:0], 1'b0);
    p.command(62, 3, ddr_pkg::READ, bank, column);
    if (!p.bad("line never read")) p.command(64, 0, ddr_pkg::READ, other, column_c);
    if (p.bad("read twice")) p.command(66, 0, ddr_pkg::READ, bank, column);
    if (p.bad("two responses with one ID change places")) begin
      p.beat(69, 4'd3, word(2)[127:64], 1'b1); p.beat(70, 4'd3, word(1)[63:0], 1'b0); p.beat(71, 4'd3, word(1)[127:64], 1'b1);
    end else begin
      if (p.bad("legal, responses with two IDs mixed")) begin
        p.address(63, 1'b0, 4'd9, 32'h50, 2); p.beat(68, 4'd9, word(2)[63:0], 1'b0); p.beat(72, 4'd9, word(2)[127:64], 1'b1); p.command(65, 1, ddr_pkg::READ, other, column_c);
        p.apb(76, 1'b0, R_STAT_RD, 32'd3);
      end else p.apb(76, 1'b0, R_STAT_RD, p.bad("STAT_RD one more") ? 32'd3 : 32'd2);
      if (!p.bad("read data before its READ")) p.beat(69, 4'd3, p.bad("wrong byte read") ? word(1)[63:0] ^ 64'h100 : word(1)[63:0] ^ (p.bad("byte without a strobe differs") ? 64'hff00_0000 : 64'h0), p.bad("RLAST too early"));
      p.beat(70, p.bad("beat with another ID") ? 4'd4 : 4'd3, word(1)[127:64], !p.bad("RLAST missing"), p.bad("RRESP is an error") ? SLVERR : OKAY);
      // The last burst has its address in cycle 61. The parts about the deadline set it to 10 cycles
      if (!p.bad("burst never ends")) p.beat(p.bad("legal, a burst ends at its deadline") ? 71 : p.bad("a burst ends after its deadline") ? 72 : 71, 4'd3, word(2)[127:64], 1'b1);
      if (p.bad("one beat too many")) p.beat(72, 4'd3, 64'h0, 1'b1);
    end

    // The counters, and the end of the work: a disable closes the rows
    p.apb(74, 1'b0, R_STAT_WR, p.bad("STAT_WR one short") ? 32'd1 : 32'd2);
    if (p.fault == "two responses with one ID change places") p.apb(76, 1'b0, R_STAT_RD, 32'd2);
    p.apb(78, 1'b0, R_STAT_ACT, 32'd2);
    if (p.bad("PRECHARGE without a reason")) begin p.command(79, 0, ddr_pkg::PRECHARGE, bank); p.address(80, 1'b0, 4'd0, 32'h40, 1); p.command(82, 0, ddr_pkg::ACTIVATE, bank, 17'(a.row)); p.command(85, 0, ddr_pkg::READ, bank, column); p.beat(90, 4'd0, word(1)[63:0], 1'b1); end
    if (p.bad("REFRESH that is not due")) p.command(79, 0, ddr_pkg::REFRESH);
    p.apb(92, 1'b1, R_CTRL, 32'h0);
    if (p.bad("address taken after the disable")) begin p.address(95, 1'b0, 4'd0, 32'h40, 1, 3, FIXED); p.beat(96, 4'd0, 64'h0, 1'b1, SLVERR); end
    if (p.bad("write address taken after the disable")) begin p.address(95, 1'b1, 4'd0, 32'h40, 1, 3, FIXED); p.data(96, 64'h0, 1'b1); p.response(98, 4'd0, SLVERR); end
    p.command(94, 0, ddr_pkg::PRECHARGE_ALL);
    if (p.bad("command after the end of the work")) p.command(125, 0, ddr_pkg::PRECHARGE_ALL);
    p.apb(95, 1'b0, R_STATUS, p.bad("not busy after a disable") ? 32'h0 : 32'h1);
    // TRP ends in the cycle 96. STATUS.BUSY may then be 1 up to the cycle 100, and INT_STATUS.IDLE is 1 from 102 on at the latest
    if (!p.bad("no interrupt for IDLE")) p.irq(p.bad("interrupt too early") ? 93 : p.bad("legal, IDLE as late as it may be") ? 102 : p.bad("IDLE too late") ? 103 : 99, 112);
    p.apb(108, 1'b0, R_STATUS, p.bad("busy after the end of the work") ? 32'h1 : 32'h0);
    p.apb(110, 1'b0, R_INT_STATUS, p.bad("INT_STATUS without IDLE") ? 32'h0 : 32'h4);
    p.apb(112, 1'b1, R_INT_STATUS, 32'h4);
    p.apb(114, 1'b1, R_STAT_CLEAR, 32'h1);
    p.apb(116, 1'b0, R_STAT_WR, p.bad("counter not cleared") ? 32'd2 : 32'd0);
    p.apb(118, 1'b0, R_STAT_CYCLES, p.bad("STAT_CYCLES not cleared") ? 32'd70 : 32'd0);
    if (p.bad("PREADY is 0")) begin p.need(120); p.frames[120].pready = 1'b0; end
    if (p.bad("PRDATA outside an access")) begin p.need(120); p.frames[120].prdata = 32'h1; end
    if (p.bad("PRDATA in a write")) p.frames[112].prdata = 32'h4;
    if (p.bad("X on ARREADY")) begin p.need(120); p.frames[120].arready = 1'bx; end
    if (p.bad("BVALID without a write")) p.response(120, 4'd9);
    if (p.bad("test ends in the data of a WRITE")) p.length = 46;          // its last cycle to be judged is 51
  endfunction

  // Story 2: refused bursts, the error log and its interrupt ------------------------------------------------------------------------

  function automatic void story_refused(player p);
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    p.apb(5, 1'b1, R_INT_ENABLE, 32'h1);
    p.apb(7, 1'b1, R_CTRL, 32'h1);
    p.address(10, 1'b0, 4'd5, 32'h104, 2, 2);                    // narrow
    p.beat(13, 4'd5, p.bad("data in a refused read") ? 64'h1 : 64'h0, p.bad("refused read too short"), p.bad("refused read answered with OKAY") ? OKAY : SLVERR);
    if (!p.bad("refused read too short")) p.beat(14, 4'd5, 64'h0, 1'b1, SLVERR);
    if (p.bad("command for a refused read")) begin p.command(12, 0, ddr_pkg::ACTIVATE, 3'd0, 17'h0); end
    p.irq(p.bad("AXI_ERR too late") ? 13 : p.bad("AXI_ERR too early") ? 10 : p.bad("legal, AXI_ERR one cycle earlier") ? 11 : 12, 27);
    p.apb(16, 1'b0, R_ERR_INFO, p.bad("ERR_INFO with another ID") ? 32'h0000_4201 : 32'h0000_5201);
    p.apb(18, 1'b0, R_ERR_ADDR, p.bad("ERR_ADDR rounded") ? 32'h100 : 32'h104);
    p.address(20, 1'b1, 4'd6, 32'h5000_0000, 1);                 // outside the memory
    p.data(21, 64'h55, 1'b1);
    p.response(23, 4'd6, p.bad("SLVERR for DECERR") ? SLVERR : DECERR);
    p.apb(25, 1'b0, R_ERR_INFO, p.bad("OVERFLOW missing") ? 32'h0000_5201 : 32'h0000_5203);
    p.apb(27, 1'b1, R_INT_STATUS, 32'h1);
    p.apb(29, 1'b1, R_ERR_INFO, 32'h3);
    // A read and a write that are refused in one cycle: the read goes first
    p.address(31, 1'b0, 4'd7, 32'h200, 1, 3, WRAP); p.address(31, 1'b1, 4'd8, 32'h300, 1, 3, FIXED);
    p.data(32, 64'h0, 1'b1); p.beat(33, 4'd7, 64'h0, 1'b1, SLVERR); p.response(34, 4'd8, SLVERR);
    p.irq(33, 36);
    p.apb(36, 1'b1, R_INT_STATUS, 32'h1);
    p.apb(38, 1'b0, R_ERR_INFO, p.bad("write before the read in the log") ? 32'h0000_8213 : 32'h0000_7203);
    p.apb(40, 1'b0, R_ERR_ADDR, 32'h200);
    // A refused write by itself, with AXI_ERR at 0 before it
    p.address(42, 1'b1, 4'd9, 32'h400, 1, 3, WRAP); p.data(43, 64'h0, 1'b1); p.response(45, 4'd9, SLVERR);
    if (!p.bad("no AXI_ERR for a write")) p.irq(44, 48);
    p.apb(48, 1'b1, R_INT_STATUS, 32'h1);
    p.need(55);
  endfunction

  // A refused address sets AXI_ERR once. Only a late set or another event can leave the bit high after the clear.
  function automatic void story_w1c(player p);
    bit late = p.bad("legal, late set meets the clear");
    bit another = p.bad("legal, another error at the clear");
    bit earlier = p.bad("legal, the bit was high already");
    bit both = p.bad("legal, a read and a write split across the clear");
    bit high = late || another || earlier || both || p.bad("AXI_ERR returns after its only event was cleared");
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    p.apb(7, 1'b1, R_CTRL, 32'h1); p.apb(9, 1'b1, R_INT_ENABLE, 32'h1);
    if (earlier || both || another) begin
      p.address(earlier ? 10 : both ? 12 : 13, 1'b1, 4'd2, 32'h80, 1, 3, FIXED);
      p.data(14, 64'h0, 1'b1); p.response(17, 4'd2, SLVERR);
    end
    p.address(12, 1'b0, 4'd1, 32'h40, 1, 3, FIXED);
    p.beat(15, 4'd1, 64'h0, 1'b1, SLVERR);
    p.irq(earlier ? 12 : late ? 14 : 13, high ? 18 : 13);
    p.apb(13, 1'b1, R_INT_STATUS, 32'h1);
    p.apb(16, 1'b0, R_INT_STATUS, high ? 32'h1 : 32'h0);
    p.apb(18, 1'b1, R_INT_STATUS, 32'h1);
  endfunction

  // Story 3: the order of requests to one line, and passes ------------------------------------------------------------------------------

  function automatic void story_order(player p);
    place_t    a = place_of(2'd1, 32'h40), far = place_of(2'd1, 32'h0100_0040);
    bit [2:0]  bank = {a.group, a.bank};
    bit [16:0] column = {7'h0, a.column, 3'b000};
    bit        early = p.bad("read passes an answered write"), late = p.bad("write passes a finished read"), newer = 1'b0;
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    p.apb(5, 1'b1, R_SCHED, 32'h1);
    p.apb(7, 1'b1, R_CTRL, 32'h1);
    // A line gets its first value
    p.address(10, 1'b1, 4'd0, 32'h40, 2); p.data(11, word(1)[63:0], 1'b0); p.data(12, word(1)[127:64], 1'b1); p.response(14, 4'd0);
    p.command(15, 0, ddr_pkg::ACTIVATE, bank, 17'(a.row)); p.command(18, 0, ddr_pkg::WRITE, bank, column); p.line(18, 0, word(1));
    // A new value, and a read whose address comes after the response: it must return the new value
    p.address(25, 1'b1, 4'd1, 32'h40, 2); p.data(26, word(3)[63:0], 1'b0); p.data(27, word(3)[127:64], 1'b1); p.response(29, 4'd1);
    p.address(30, 1'b0, 4'd2, 32'h40, 1);
    p.command(early ? 32 : 36, 0, ddr_pkg::READ, bank, column);
    p.command(early ? 36 : 32, 0, ddr_pkg::WRITE, bank, column); p.line(early ? 36 : 32, 0, word(3));
    p.beat(43, 4'd2, early ? word(1)[63:0] : word(3)[63:0], 1'b1);
    // A read, and a write whose address comes after its last beat: the write stands behind the read
    p.address(50, 1'b0, 4'd3, 32'h48, 1);
    p.command(late ? 60 : 52, 0, ddr_pkg::READ, bank, column);
    p.beat(p.bad("beat in the cycle of its READ") ? 52 : 57, 4'd3, word(3)[127:64], 1'b1);
    p.address(58, 1'b1, 4'd4, 32'h40, 1); p.data(59, word(5)[63:0], 1'b1); p.response(62, 4'd4);
    p.command(late ? 59 : 62, 0, ddr_pkg::WRITE, bank, column); p.line(late ? 59 : 62, 0, word(5), 16'h00ff);
    // Nothing orders a read and a write that are open together. The read may see the old value or the new one
    if (p.bad("legal, read before an open write") || p.bad("legal, read after an open write") || p.bad("old value after the WRITE")) begin
      bit after = p.fault != "legal, read before an open write";
      newer = 1'b1;
      p.address(64, 1'b1, 4'd8, 32'h40, 1); p.data(65, word(6)[63:0], 1'b1); p.address(65, 1'b0, 4'd9, 32'h40, 1);
      p.command(after ? 66 : 67, 0, ddr_pkg::WRITE, bank, column); p.line(after ? 66 : 67, 0, word(6), 16'h00ff);
      p.command(after ? 67 : 66, 0, ddr_pkg::READ, bank, column); p.response(67, 4'd8);
      p.beat(73, 4'd9, p.fault == "legal, read after an open write" ? word(6)[63:0] : word(5)[63:0], 1'b1);
    end
    // Two reads of the open row go before one of another row in the same bank. With MAX_PASS 1 only one may
    p.address(70, 1'b0, 4'd5, 32'h0100_0040, 1); p.address(71, 1'b0, 4'd6, 32'h40, 1); p.address(72, 1'b0, 4'd7, 32'h48, 1);
    p.command(74, 0, ddr_pkg::READ, bank, column);
    if (p.bad("one pass too many")) p.command(75, 1, ddr_pkg::READ, bank, column);
    if (!p.bad("ACTIVATE without a PRECHARGE")) p.command(76, 0, ddr_pkg::PRECHARGE, bank);
    p.command(79, 0, ddr_pkg::ACTIVATE, {far.group, far.bank}, 17'(far.row));
    p.command(82, 0, ddr_pkg::READ, {far.group, far.bank}, {7'h0, far.column, 3'b000});
    if (!p.bad("one pass too many")) begin
      p.command(84, 0, ddr_pkg::PRECHARGE, bank); p.command(87, 0, ddr_pkg::ACTIVATE, bank, 17'(a.row)); p.command(90, 0, ddr_pkg::READ, bank, column);
    end
    p.beat(80, 4'd6, newer ? word(6)[63:0] : word(5)[63:0], 1'b1); p.beat(89, 4'd5, 64'h0, 1'b1); p.beat(96, 4'd7, word(3)[127:64], 1'b1);
    p.need(105);
  endfunction

  // Story 4: refresh with TREFI 64 and TRFC 16 cycles, in idle time and under a request that waits, and a disable -------------------------

  function automatic void story_refresh(player p);
    place_t   a = place_of(2'd1, 32'h40), c = place_of(2'd1, 32'h60);                            // two lines in one row
    bit [2:0] bank = {a.group, a.bank};
    int       on = 13, tick = on + 1 + 64;                       // the edge of cycle 13 enables the block, and that of cycle 77 ends an interval
    int       first = tick + 10, first_phase = 0, urgent = tick + 8 * 64, second = urgent + 8, second_phase = 0;
    bit       early_read = 1'b0;
    if (p.bad("legal, REFRESH in the last slot of 40 idle cycles")) begin first = tick + 39; first_phase = 3; end
    if (p.bad("REFRESH after 40 idle cycles")) first = tick + 40;
    if (p.bad("legal, urgent REFRESH in the last slot of 40 cycles")) begin second = urgent + 39; second_phase = 3; early_read = 1'b1; end
    if (p.bad("urgent REFRESH after 40 cycles")) begin second = urgent + 40; early_read = 1'b1; end
    // Such a write does not wait before its last beat (section 1.4), so the block is idle, and the REFRESH may not wait for the data
    if (p.bad("write without its data, and no REFRESH")) begin
      first = tick + 42;
      p.address(tick + 3, 1'b1, 4'd3, 32'h40, 1); p.data(tick + 43, 64'h0, 1'b1); p.response(tick + 45, 4'd3);
      p.command(tick + 51, 0, ddr_pkg::WRITE, bank, {7'h0, a.column, 3'b000}); p.line(tick + 51, 0, 128'h0, 16'h00ff);
    end
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    p.apb(7, 1'b1, R_REFRESH, 32'h0007_0040); p.apb(9, 1'b1, R_TIM1, 32'h0040_0c27);
    p.apb(on, 1'b1, R_CTRL, 32'h1);
    p.apb(tick - 1, 1'b0, R_STATUS, p.bad("debt too early") ? 32'h10 : 32'h0);
    p.apb(tick + 1, 1'b0, R_STATUS, p.bad("debt missing") ? 32'h0 : 32'h10);
    if (p.bad("REFRESH before the debt")) p.command(tick - 2, 0, ddr_pkg::REFRESH);
    if (!p.bad("REFRESH counted, not sent")) p.command(first, first_phase, ddr_pkg::REFRESH);
    // The first cycle with the lower debt is that of the REFRESH, tick + 10, or one of the 3 before it
    if (p.bad("legal, debt retired 3 cycles before its REFRESH")) p.apb(tick + 7, 1'b0, R_STATUS, 32'h0);
    if (p.bad("debt retired 4 cycles before its REFRESH")) p.apb(tick + 6, 1'b0, R_STATUS, 32'h0);
    if (p.bad("legal, debt retired in the cycle of its REFRESH")) p.apb(tick + 9, 1'b0, R_STATUS, 32'h10);
    if (p.bad("debt retired after its REFRESH")) p.apb(tick + 10, 1'b0, R_STATUS, 32'h10);
    p.apb(tick + 44, 1'b0, R_STATUS, p.fault == "write without its data, and no REFRESH" ? 32'h1 : 32'h0);
    p.apb(tick + 46, 1'b0, R_STAT_REF, p.bad("STAT_REF not counted") ? 32'h0 : 32'h1);
    // A row stays open, and another request waits from before the next interval on. So the debt grows to 8, and is urgent
    p.address(tick + 48, 1'b0, 4'd1, 32'h40, 1); p.command(tick + 50, 0, ddr_pkg::ACTIVATE, bank, 17'(a.row));
    p.command(tick + 53, 0, ddr_pkg::READ, bank, {7'h0, a.column, 3'b000}); p.beat(tick + 59, 4'd1, 64'h0, 1'b1);
    if (!p.bad("idle with an open row, and no REFRESH")) p.address(tick + 60, 1'b0, 4'd2, 32'h60, 1);
    p.apb(urgent - 1, 1'b0, R_STATUS, p.fault == "idle with an open row, and no REFRESH" ? 32'h70 : 32'h71);
    if (p.bad("legal, READ in the second cycle of an urgent refresh")) early_read = 1'b1;
    if (early_read) p.command(urgent + 1, 0, ddr_pkg::READ, bank, {7'h0, c.column, 3'b000});
    if (p.bad("READ in the third cycle of an urgent refresh")) begin p.command(urgent + 2, 0, ddr_pkg::READ, bank, {7'h0, c.column, 3'b000}); early_read = 1'b1; end
    if (p.fault == "idle with an open row, and no REFRESH") early_read = 1'b1;
    else if (early_read) p.beat(urgent + 7, 4'd2, 64'h0, 1'b1);
    if (!p.bad("REFRESH with an open bank")) p.command(urgent + 4, 0, ddr_pkg::PRECHARGE_ALL);
    if (!p.bad("urgent refresh forgotten")) p.command(second, second_phase, ddr_pkg::REFRESH);
    // The request gets its READ, and then the block is idle again and pays the debt
    if (!early_read) begin
      if (p.bad("PRECHARGE, and no REFRESH")) begin p.command(urgent + 24, 0, ddr_pkg::ACTIVATE, bank, 17'(a.row)); p.command(urgent + 25, 0, ddr_pkg::PRECHARGE, bank); end
      p.command(urgent + 26, 0, ddr_pkg::ACTIVATE, bank, 17'(a.row)); p.command(urgent + 27, 0, ddr_pkg::READ, bank, {7'h0, c.column, 3'b000});
      p.beat(urgent + 32, 4'd2, 64'h0, 1'b1);
      p.command(urgent + 36, 0, ddr_pkg::PRECHARGE, bank);
    end
    // The row that was closed for the REFRESH had its READ, and a request comes before the REFRESH
    if (p.bad("request before the REFRESH")) begin
      p.address(urgent + 37, 1'b0, 4'd1, 32'h40, 1); p.command(urgent + 38, 0, ddr_pkg::ACTIVATE, bank, 17'(a.row));
      p.command(urgent + 42, 0, ddr_pkg::READ, bank, {7'h0, a.column, 3'b000}); p.beat(urgent + 46, 4'd1, 64'h0, 1'b1);
      p.command(urgent + 47, 0, ddr_pkg::PRECHARGE, bank);
    end
    p.command(urgent + 50, 0, ddr_pkg::REFRESH);
    // 6 are due now, 7 from tick + 576 on, and one more from tick + 640 on. The disable comes before tick + 704: the debt grows no more
    for (int n = 0; n < 8; n++) p.command(tick + 600 + 17 * n, 0, ddr_pkg::REFRESH);
    p.apb(tick + 660, 1'b1, R_CTRL, 32'h0);
    p.apb(tick + 745, 1'b0, R_STATUS, 32'h0);
    p.apb(tick + 747, 1'b0, R_STATUS, 32'h0);
    p.need(tick + 750);
  endfunction

  // Story 5: a TRFC of 1023 slots, longer than three intervals. Only so may the debt become 9 -----------------------------------------------

  function automatic void story_late(player p);
    int on = 13, tick = on + 1 + 64, nine = tick + 11 * 64;
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    p.apb(7, 1'b1, R_REFRESH, 32'h0007_0040); p.apb(9, 1'b1, R_TIM1, 32'h03ff_0c27); p.apb(11, 1'b1, R_INT_ENABLE, 32'h2);
    p.apb(on, 1'b1, R_CTRL, 32'h1);
    // The debt is 1 at tick. TRFC ends 255.75 cycles after each REFRESH, and four intervals end meanwhile
    p.command(tick + 10, 0, ddr_pkg::REFRESH);
    p.command(tick + 270, 0, ddr_pkg::REFRESH);
    p.command(tick + 530, 0, ddr_pkg::REFRESH);
    p.apb(nine - 2, 1'b0, R_STATUS, 32'h80);
    if (!p.bad("REF_LATE missing"))
      p.irq(p.bad("REF_LATE too early") ? nine - 1 : p.bad("REF_LATE too late") ? nine + 2 : p.bad("legal, REF_LATE in the first cycle of the debt") ? nine : nine + 1, nine + 8);
    p.apb(nine + 4, 1'b0, R_STATUS, p.bad("debt above 9") ? 32'ha0 : 32'h90);
    p.apb(nine + 8, 1'b1, R_INT_STATUS, 32'h2);
    // The refresh at the end of the next interval is lost. TRFC ends in phase 3 of tick + 785, and 40 cycles later the REFRESH is late
    if (p.bad("legal, REFRESH in the last slot of 40 cycles after TRFC")) p.command(tick + 825, 2, ddr_pkg::REFRESH);
    else if (p.bad("REFRESH after 40 cycles from the end of TRFC")) p.command(tick + 825, 3, ddr_pkg::REFRESH);
    else p.command(tick + 790, 0, ddr_pkg::REFRESH);
    p.apb(tick + 812, 1'b1, R_INT_ENABLE, 32'h0);
    p.apb(tick + 830, 1'b0, R_STATUS, p.bad("lost refresh in the debt") ? 32'h90 : 32'h80);
    p.need(tick + 830);
  endfunction

  // Story 6: 8 bursts of each direction may be outstanding ----------------------------------------------------------------------------------

  function automatic void story_limits(player p);
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    p.apb(7, 1'b1, R_CTRL, 32'h1);
    for (int n = 0; n < 8; n++) begin
      p.address(10 + n, 1'b0, 4'(n), 32'h0, 1, 3, FIXED); p.address(10 + n, 1'b1, 4'(n), 32'h0, 1, 3, FIXED);
      p.data(11 + n, 64'h0, 1'b1);
      p.beat(24 + n, 4'(n), 64'h0, 1'b1, SLVERR); p.response(24 + n, 4'(n), SLVERR);
    end
    p.need(20);
    if (p.bad("ARREADY with 8 reads open")) p.frames[20].arready = 1'b1;
    if (p.bad("AWREADY with 8 writes open")) p.frames[20].awready = 1'b1;
    if (p.bad("WREADY without a burst")) p.frames[20].wready = 1'b1;
    p.need(45);
  endfunction

  // Story 7: a clear of the statistics next to a REFRESH of software, which counts too -----------------------------------------------------

  function automatic void story_clear(player p);
    int after = p.bad("legal, a clear takes a REFRESH that comes 4 cycles later") ? 34 : 35;
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    p.apb(7, 1'b1, R_SW_CMD, 32'h0002_0000);
    p.command(p.bad("legal, a REFRESH counts after a clear in the next cycle") ? 9 : 8, 0, ddr_pkg::REFRESH);
    p.apb(10, 1'b1, R_STAT_CLEAR, 32'h1);
    p.apb(20, 1'b0, R_STAT_REF, 32'(p.fault == "legal, a REFRESH counts after a clear in the next cycle" || p.bad("a REFRESH counts after a clear 2 cycles later")));
    p.apb(28, 1'b1, R_STAT_CLEAR, 32'h1);
    p.apb(30, 1'b1, R_STAT_CLEAR, 32'h1);
    p.apb(32, 1'b1, R_SW_CMD, 32'h0002_0000);
    p.command(after, 0, ddr_pkg::REFRESH);
    p.apb(44, 1'b0, R_STAT_REF, 32'(after == 35 && !p.bad("a clear takes a REFRESH that comes 5 cycles later")));
  endfunction

  // Story 8: a reset in the middle ---------------------------------------------------------------------------------------------------------------

  function automatic void story_reset(player p);
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    p.apb(7, 1'b1, R_CTRL, 32'h1);
    p.address(10, 1'b0, 4'd1, 32'h40, 1);
    p.need(20); p.frames[14].rst_n = 1'b0; p.pins_to = 14;
    // A second reset in or after the 4 cycles in which a command of software may stand. The command never comes
    for (int k = 1; k <= 5; k++)
      if (p.bad($sformatf(k < 5 ? "legal, a reset %0d cycles after a write to SW_CMD" : "no command, and a reset %0d cycles after the write to SW_CMD", k))) begin
        p.apb(20, 1'b1, R_SW_CMD, 32'h0002_0000);
        p.need(20 + k); p.frames[20+k].rst_n = 1'b0;
      end
    if (p.bad("ARREADY after a reset")) p.frames[15].arready = 1'b1;
    if (p.bad("answer to a burst before the reset")) p.beat(17, 4'd1, 64'h0, 1'b1);
    p.apb(18, 1'b0, R_CTRL, p.bad("CTRL keeps its value") ? 32'h1 : 32'h0);
    p.need(30);
  endfunction

  // Story 9: a measurement of three reads and two writes. The numbers that check_speed() wants are counted by hand here ---------------------------

  function automatic void story_speed(player p);
    place_t    a = place_of(2'd1, 32'h40), c = place_of(2'd1, 32'h50), d = place_of(2'd1, 32'h60);
    bit [2:0]  bank = {a.group, a.bank}, other = {c.group, c.bank};
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    if (p.bad("a setting is not the reset value")) p.apb(5, 1'b1, R_SCHED, 32'h11);
    p.apb(7, 1'b1, R_CTRL, 32'h1);
    // The reads are offered in the cycles 10 to 12, and the block takes each at once
    p.address(10, 1'b0, 4'd0, 32'h40, 1); p.address(p.bad("a gap in the addresses") ? 13 : 11, 1'b0, 4'd1, 32'h50, 1);
    p.address(p.fault == "a gap in the addresses" ? 14 : 12, 1'b0, p.bad("an ID out of turn") ? 4'd3 : 4'd2, 32'h60, 1, p.bad("a refused burst") ? 2 : 3);
    p.command(14, 0, ddr_pkg::ACTIVATE, bank, 17'(a.row)); p.command(14, 1, ddr_pkg::ACTIVATE, other, 17'(c.row));
    p.command(17, 0, ddr_pkg::READ, bank, {7'h0, a.column, 3'b000}); p.command(18, 0, ddr_pkg::READ, other, {7'h0, c.column, 3'b000});
    if (p.fault != "a refused burst") p.command(19, 0, ddr_pkg::READ, bank, {7'h0, d.column, 3'b000});
    // Slot 68 + CL 11 + 3 is the last one with data. It lies in the cycle 20, so the line comes back in the cycle 22
    p.phy_returns(p.bad("the PHY is late") ? 25 : p.bad("the PHY is early") ? 21 : 22); p.phy_returns(23); p.phy_returns(24);
    p.beat(24, 4'd0, 64'h0, 1'b1); p.beat(25, 4'd1, 64'h0, 1'b1); p.beat(26, p.fault == "an ID out of turn" ? 4'd3 : 4'd2, 64'h0, 1'b1, p.fault == "a refused burst" ? SLVERR : OKAY);
    if (p.bad("the writes did not come")) return;
    // Two writes, one of them with 5 strobes. The WRITE at slot 4 * 34 is the change of direction, 136 - 76 - 4 clocks after the last READ
    p.address(28, 1'b1, 4'd0, 32'h40, 1); p.address(p.bad("a gap in the write addresses") ? 30 : 29, 1'b1, p.bad("a write ID out of turn") ? 4'd2 : 4'd1, 32'h50, 1);
    p.data(28 + 1, 64'h1, 1'b1); p.data(p.bad("a gap in the data") ? 32 : p.fault == "a gap in the write addresses" ? 31 : 30, 64'h2, 1'b1, 8'h1f);
    p.command(34, 0, ddr_pkg::WRITE, bank, {7'h0, a.column, 3'b000}); p.line(34, 0, 128'h1, 16'h00ff);
    p.command(35, 0, ddr_pkg::WRITE, other, {7'h0, c.column, 3'b000}); p.line(35, 0, 128'h2, 16'h001f);
    p.response(33, 4'd0); p.response(36, p.fault == "a write ID out of turn" ? 4'd2 : 4'd1);
    p.need(20); p.need(31);
    if (p.bad("BREADY is 0")) p.frames[31].bready = 1'b0;
    if (p.bad("RREADY is 0")) p.frames[20].rready = 1'b0;
    if (p.bad("a REFRESH")) p.command(40, 0, ddr_pkg::REFRESH);
    p.need(45);
    if (p.bad("a reset")) begin p.frames[44].rst_n = 1'b0; p.pins_to = 44; end
  endfunction

  // Story 10: the idle block closes a row for a refresh that is not due yet. A disable, a REFRESH of software and an enable follow, and the
  // next command of the block has to be the REFRESH all the same

  function automatic void story_again(player p);
    place_t   a = place_of(2'd1, 32'h40);
    bit [2:0] bank = {a.group, a.bank};
    int       on = 50, tick = on + 1 + 64;
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    p.apb(5, 1'b1, R_REFRESH, 32'h0007_0040); p.apb(7, 1'b1, R_CTRL, 32'h1);
    p.address(10, 1'b0, 4'd1, 32'h40, 1); p.command(14, 0, ddr_pkg::ACTIVATE, bank, 17'(a.row));
    p.command(17, 0, ddr_pkg::READ, bank, {7'h0, a.column, 3'b000}); p.beat(24, 4'd1, 64'h0, 1'b1);
    p.command(30, 0, ddr_pkg::PRECHARGE, bank);
    p.apb(34, 1'b1, R_CTRL, 32'h0);
    p.apb(41, 1'b1, R_SW_CMD, 32'h0002_0000); p.command(42, 0, ddr_pkg::REFRESH);
    p.apb(on, 1'b1, R_CTRL, 32'h1);
    if (p.bad("request before the REFRESH, after an enable")) begin
      p.address(on + 5, 1'b0, 4'd1, 32'h40, 1); p.command(on + 8, 0, ddr_pkg::ACTIVATE, bank, 17'(a.row));
      p.command(on + 11, 0, ddr_pkg::READ, bank, {7'h0, a.column, 3'b000}); p.beat(on + 18, 4'd1, 64'h0, 1'b1);
      p.command(tick + 2, 0, ddr_pkg::PRECHARGE, bank);
    end
    p.command(tick + 6, 0, ddr_pkg::REFRESH);
    p.need(tick + 12);
  endfunction

  // Story 11: two reads of a counter say more than each by itself. Two commands of software with a WAIT of 0 stand in the cycles 9 and 30 ------------

  function automatic void story_reads(player p);
    int busy = p.bad("legal, the fewest busy cycles") || p.bad("STAT_CYCLES goes on after its last cycle") ? 2 : 5, late, again;
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    p.apb(7, 1'b1, R_SW_CMD, 32'h0002_0000);
    p.command(9, 0, ddr_pkg::REFRESH);
    // The count comes between the cycles 6 and 12, so either value is right in both reads. But it does not go back
    p.apb(9, 1'b0, R_STAT_REF, 32'(p.bad("legal, counted in both reads") || p.bad("a counter goes back")));
    p.apb(11, 1'b0, R_STAT_REF, 32'(p.fault != "a counter goes back" && !p.bad("legal, counted in neither read")));
    // STATUS.BUSY is 1 in the cycles 8 and 9 and in up to 4 more, and then no cycle counts any more
    p.apb(16, 1'b0, R_STAT_CYCLES, 32'(busy));
    p.apb(18, 1'b0, R_STAT_CYCLES, p.bad("STAT_CYCLES goes back") ? 32'd2 : p.fault == "STAT_CYCLES goes on after its last cycle" ? 32'd6 : 32'(busy));
    // The clear comes one cycle after the second command. It takes a count that has shown already, and may leave one that has not
    late = p.bad("legal, a clear leaves the count of the cycle before") ? 1 : 0;
    again = late || p.bad("a clear leaves a count that has shown") ? 1 : 0;
    p.apb(27, 1'b1, R_SW_CMD, 32'h0002_0000);
    p.command(30, 0, ddr_pkg::REFRESH);
    p.apb(29, 1'b0, R_STAT_REF, 32'(late ? 1 : 2));
    p.apb(31, 1'b1, R_STAT_CLEAR, 32'h1);
    p.apb(40, 1'b0, R_STAT_REF, 32'(again));
    p.need(45);
  endfunction

  // Story 12: AXI_ERR and REF_LATE come at one time, and irq does not say which of them it shows. TREFI is 64 and TRFC 1023, as in story 5 -------------

  function automatic void story_both(player p);
    int on = 13, tick = on + 1 + 64, nine = tick + 11 * 64;
    bit irq = 1'b1, cleared = 1'b0;
    bit [1:0] now = 2'b11, after = 2'b11;
    for (int k = 0; k < 8; k++) if (p.bad($sformatf("irq is %0d, and INT_STATUS is %0d in the same cycle", k / 4, k % 4))) begin irq = 1'(k / 4); now = 2'(k); end
    for (int k = 0; k < 4; k++) if (p.bad($sformatf("irq was 1, and INT_STATUS is %0d after INT_ENABLE has become 0", k))) begin cleared = 1'b1; after = 2'(k); end
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    p.apb(7, 1'b1, R_REFRESH, 32'h0007_0040); p.apb(9, 1'b1, R_TIM1, 32'h03ff_0c27); p.apb(11, 1'b1, R_INT_ENABLE, 32'h3);
    p.apb(on, 1'b1, R_CTRL, 32'h1);
    for (int n = 0; n < 3; n++) p.command(tick + 10 + 260 * n, 0, ddr_pkg::REFRESH);
    p.apb(nine - 2, 1'b0, R_STATUS, 32'h80);
    p.address(nine - 1, 1'b0, 4'd5, 32'h100, 1, 3, FIXED); p.beat(nine + 9, 4'd5, 64'h0, 1'b1, SLVERR);
    // Both bits come in the cycle `nine` or in the next one
    if (!cleared) begin
      p.apb(nine, 1'b0, R_INT_STATUS, 32'(now));
      if (irq) p.irq(nine, nine);
      p.irq(nine + 1, nine + 12);
      p.apb(nine + 6, 1'b0, R_INT_STATUS, 32'h3);
      p.apb(nine + 12, 1'b1, R_INT_STATUS, 32'h3);
    end else begin
      // irq is 1 before and after W1C. One event has set its bit before the clear, the other on the same edge as the clear.
      p.apb(nine, 1'b1, R_INT_STATUS, 32'h3);
      p.irq(nine, nine + 4);
      p.apb(nine + 4, 1'b1, R_INT_ENABLE, 32'h0);
      p.apb(nine + 8, 1'b0, R_INT_STATUS, 32'(after));
    end
    p.need(nine + 13);
  endfunction

  // Story 13: passes between a read and the writes. The lines 0x00 and 0x20 and the others here lie in one row of one bank ------------------------------------

  function automatic void story_passes(player p);
    place_t   at[4];
    bit [2:0] bank;
    int       most = 2;
    foreach (at[n]) at[n] = place_of(2'd1, 32'h20 * n);
    bank = {at[0].group, at[0].bank};
    p.apb(3, 1'b1, R_PINS, 32'h3); p.pins_from = 5;
    if (p.bad("a write is passed by a write and by the read behind it") || p.bad("the same, and AXI has the order") || p.bad("no order keeps the limit") ||
        p.bad("a later READ settles an earlier pass")) most = 1;
    if (p.bad("legal, any order of a read and a write with MAX_PASS 0")) most = 0;
    p.apb(5, 1'b1, R_SCHED, 32'(most));
    p.apb(7, 1'b1, R_CTRL, 32'h1);
    // Two writes, to the lines 0 and 1
    p.address(11, 1'b1, 4'd0, 32'h0, 1); p.address(12, 1'b1, 4'd1, 32'h20, 1);
    p.data(13, 64'h1, 1'b1); p.data(14, 64'h2, 1'b1);
    p.response(15, 4'd0); p.response(16, 4'd1);
    p.command(20, 0, ddr_pkg::ACTIVATE, bank, 17'(at[0].row));
    if (p.fault == "legal, any order of a read and a write with MAX_PASS 0") begin
      // Nothing says where the read of line 2 stands
      p.address(14, 1'b0, 4'd2, 32'h40, 1);
      serve(p, 24, 1'b0, at[2]); serve(p, 30, 1'b1, at[0], 64'h1); serve(p, 34, 1'b1, at[1], 64'h2);
      p.beat(40, 4'd2, 64'h0, 1'b1);
    end else if (p.bad("legal, one order of three keeps the limit") || p.fault == "no order keeps the limit") begin
      // The reads of the lines 2 and 3 go out in the wrong order, between the two writes, which do so, too. The first read has been passed by a read
      // already, so the write that went before it must stand before it, and with it the other write. This one is then passed by all three
      p.address(14, 1'b0, 4'd2, 32'h40, 1); p.address(15, 1'b0, 4'd3, 32'h60, 1);
      serve(p, 24, 1'b1, at[1], 64'h2); serve(p, 30, 1'b0, at[3]); serve(p, 34, 1'b0, at[2]); serve(p, 38, 1'b1, at[0], 64'h1);
      p.beat(40, 4'd3, 64'h0, 1'b1); p.beat(44, 4'd2, 64'h0, 1'b1);
    end else if (p.bad("legal, a later READ settles an earlier pass") || p.fault == "a later READ settles an earlier pass") begin
      // The read of line 2 goes first, and nobody knows whether it has passed the write of line 0. The older read of line 1 comes after both writes
      // and returns the new data, so it does
      p.address(14, 1'b0, 4'd2, 32'h20, 1); p.address(15, 1'b0, 4'd3, 32'h40, 1);
      serve(p, 24, 1'b0, at[2]); serve(p, 30, 1'b1, at[1], 64'h2); serve(p, 34, 1'b1, at[0], 64'h1); serve(p, 38, 1'b0, at[1]);
      p.beat(36, 4'd3, 64'h0, 1'b1); p.beat(44, 4'd2, 64'h2, 1'b1);
    end else begin
      // The line of the read is that of the second write, so the order is the first write, the second one and the read
      p.address(p.fault == "the same, and AXI has the order" ? 18 : 14, 1'b0, 4'd2, 32'h20, 1);
      serve(p, 24, 1'b1, at[1], 64'h2); serve(p, 30, 1'b0, at[1]); serve(p, 34, 1'b1, at[0], 64'h1);
      p.beat(40, 4'd2, 64'h2, 1'b1);
    end
    p.need(50);
  endfunction

  function automatic void serve(player p, int at, bit write, place_t place, bit [63:0] value = 64'h0);
    p.command(at, 0, write ? ddr_pkg::WRITE : ddr_pkg::READ, {place.group, place.bank}, {7'h0, place.column, 3'b000});
    if (write) p.line(at, 0, 128'(value), 16'h00ff);
  endfunction

  // The parts -------------------------------------------------------------------------------------------------------------------------------------

  class test extends uvm_test;
    ddr_mc_scoreboard   scoreboard;
    ddr_mc_perf_monitor perf;
    int                 parts, checks;

    `uvm_component_utils(test)

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    virtual function void build_phase(uvm_phase phase);
      scoreboard = ddr_mc_scoreboard::type_id::create("scoreboard", this);
      perf = ddr_mc_perf_monitor::type_id::create("perf", this);
      perf.scoreboard = scoreboard;
    endfunction

    task play(string story, string fault, string labels);
      player p = new;
      p.fault = fault;
      case (story)
        "first":   story_first(p);
        "refused": story_refused(p);
        "order":   story_order(p);
        "refresh": story_refresh(p);
        "late":    story_late(p);
        "limits":  story_limits(p);
        "reset":   story_reset(p);
        "clear":   story_clear(p);
        "again":   story_again(p);
        "reads":   story_reads(p);
        "both":    story_both(p);
        "w1c":     story_w1c(p);
        "passes":  story_passes(p);
        "speed":   begin story_speed(p); perf.start(3, 2); end
      endcase
      $display("PART %s, %s: %s", story, fault == "" ? "no fault" : fault, labels);
      if (fault != "" && !p.tried) `uvm_error("TB_FAULT", {"the story has no place for the fault ", fault})
      parts++;
      for (int c = 0; c < p.length + ddr_mc_scoreboard::AHEAD + 6; c++) begin
        ddr_mc_ports_t s = p.frames.exists(c) ? p.frames[c] : player::idle();
        if (p.pins_from >= 0 && c >= p.pins_from && c <= p.pins_to) {s.phy_reset_n, s.phy_cke} = 2'b11;
        give(s);
      end
      scoreboard.judge_end();
      if (story == "speed") begin
        perf.stop();
        if (fault == "") check_speed();
      end
      reset();
      checks++;
    endtask

    function void same(string what, int value, int by_hand);
      checks++;
      if (value != by_hand) `uvm_error("TB_BY_HAND", $sformatf("%s is %0d, and %0d by hand", what, value, by_hand))
    endfunction

    function void check_speed();
      same("cycles", perf.cycles(), 26);                         // from 10 to 36
      same("bytes", int'(perf.bytes), 37);                       // 3 * 8 of the reads, 8 + 5 of the writes
      same("latencies", perf.latencies.size(), 3);
      foreach (perf.latencies[n]) same("a latency", perf.latencies[n], 14);
      same("the greatest latency", perf.latency_max, 14);
      same("READ and WRITE", perf.columns, 5);
      same("ACTIVATE", perf.activates, 2);
      same("changes of direction", perf.turns, 1);
      same("clocks of a change of direction", perf.turn_clocks, 56);
      same("REFRESH", perf.refreshes, 0);
    endfunction

    // A counter wraps at 2^32 (section 5.10), which no story is long enough for
    function void check_wrap();
      ddr_mc_count c = new;
      longint      near = 64'h1_0000_0000;
      $display("PART wrap, no fault: ");
      c.reset();
      same("a read below the wrap", int'(c.seen(32'hffff_fffe, near - 4, near + 1)), 1);
      same("a read below the one before", int'(c.seen(32'hffff_fffd, near - 3, near + 2)), 0);
      same("a read above the wrap", int'(c.seen(32'h1, near - 2, near + 3)), 1);
      same("a read that goes back over the wrap", int'(c.seen(32'hffff_ffff, near - 2, near + 3)), 0);
      same("a read above the most", int'(c.seen(32'h4, near - 2, near + 3)), 0);
      c.clear(near, near + 3);                         // it has shown near + 1, so 1 to 3 more commands than `near` are gone
      same("a read after the clear", int'(c.seen(32'h3, near + 4, near + 4)), 1);
      same("the same command before the clear and after it", int'(c.seen(32'h4, near + 4, near + 4)), 0);
    endfunction

    // The check of MAX_PASS against every order that there is. Up to 4 reads and 4 writes get their commands in a random order, some facts of
    // section 5.5 are given, and ddr_mc_passes has to find an order exactly when one of the at most 70 has all facts and keeps the limit
    function void check_orders();
      int found[2];
      $display("PART orders, no fault: ");
      repeat (4000) begin
        ddr_mc_passes passes = new;
        int           count[2] = '{$urandom_range(4, 1), $urandom_range(4, 1)}, limit = $urandom_range(3), row[$], when_[2][4], place[4];
        bit           says = 1'b1, fact[4][4], first[4][4], exists_ = 1'b0;
        for (int w = 0; w < count[1]; w++) void'(passes.add_write(0));
        for (int r = 0; r < count[0]; r++) void'(passes.add_read(0));
        for (int d = 0; d < 2; d++) for (int n = 0; n < count[d]; n++) row.push_back(4 * d + n);
        row.shuffle();
        foreach (row[k]) begin
          bit d = row[k] >= 4;
          int n = row[k] % 4, other = $urandom_range(count[!d] - 1);
          when_[d][n] = k;
          // Now and then the request has its line in common with one of the other direction that has had its command
          if ($urandom_range(2) == 0 && row.find_first_index(x) with (x == 4 * int'(!d) + other)[0] < k) begin
            int w = d ? n : other, r = d ? other : n;
            fact[w][r] = 1'b1; first[w][r] = !d;
            if (!passes.fact(!d, w, r) || passes.no_order) says = 1'b0;
          end
          passes.serve(d, n, limit);
          if (passes.too_often.size() > 0 || passes.no_order) says = 1'b0;
        end
        // place[r] is the number of writes before the read r. It never falls
        for (int code = 0; code < 625; code++) begin
          bit right = 1'b1;
          for (int r = 0, c = code; r < 4; r++, c /= 5) place[r] = c % 5;
          for (int r = 0; r < 4; r++) if (r < count[0] ? place[r] > count[1] || (r > 0 && place[r] < place[r-1]) : place[r] != 0) right = 1'b0;
          if (!right) continue;
          for (int w = 0; w < count[1]; w++) for (int r = 0; r < count[0]; r++) if (fact[w][r] && first[w][r] != (w < place[r])) right = 1'b0;
          for (int d = 0; d < 2; d++) for (int n = 0; n < count[d]; n++) begin
            int passed = 0;
            for (int m = n + 1; m < count[d]; m++) if (when_[d][m] < when_[d][n]) passed++;
            for (int m = 0; m < count[!d]; m++) if (when_[!d][m] < when_[d][n] && (d ? n < place[m] : m >= place[n])) passed++;
            if (passed > limit) right = 1'b0;
          end
          if (right) begin exists_ = 1'b1; break; end
        end
        found[exists_]++;
        if (says != exists_) `uvm_error("TB_ORDER", $sformatf("%0d reads and %0d writes, MAX_PASS %0d, commands %p: an order %0s", count[0], count[1], limit, row, exists_ ? "exists" : "does not exist"))
      end
      checks++;
      if (found[0] < 500 || found[1] < 500) `uvm_error("TB_ORDER", $sformatf("only %0d cases without an order and %0d with one", found[0], found[1]))
      $display("ORDERS %0d cases without an order, %0d with one", found[0], found[1]);
    endfunction

    task give(ddr_mc_ports_t s);
      #5ns;
      scoreboard.write(s);
      perf.write(s);
    endtask

    // The scoreboard works some cycles behind. So a part ends with a reset, before the line PART of the next one
    task reset();
      ddr_mc_ports_t s = player::idle();
      s.rst_n = 1'b0;
      repeat (ddr_mc_scoreboard::AHEAD + 2) give(s);
    endtask

    // The story, the fault, and the IDs that it has to give
    virtual task all_parts();
      play("first", "", "");
      play("first", "pins late", "SCB_PINS");
      play("first", "wrong ID register", "SCB_REGISTER");
      play("first", "irq without its enable", "SCB_IRQ");
      play("first", "CL below its range taken", "SCB_REFUSAL");
      play("first", "allowed write refused", "SCB_REFUSAL");
      play("first", "strobes taken", "SCB_REFUSAL");
      play("first", "offset without a register taken", "SCB_REFUSAL");
      play("first", "software command lost", "SCB_SW_CMD");
      play("first", "software command late", "SCB_SW_CMD SCB_COMMAND");
      play("first", "software command in phase 1", "SCB_SW_CMD SCB_COMMAND");
      play("first", "software command wrong", "SCB_SW_CMD");
      play("first", "software command to a bank", "SCB_SW_CMD");
      play("first", "not busy with a software command", "SCB_REGISTER");
      play("first", "setting taken while busy", "SCB_REFUSAL");
      play("first", "busy for 5 more cycles", "SCB_REGISTER");
      play("first", "IDLE not cleared", "SCB_REGISTER");
      play("first", "setting taken while enabled", "SCB_REFUSAL");
      play("first", "write data before its address", "SCB_READY");
      play("first", "response before the last beat", "SCB_STRAY SCB_MISSING SCB_REGISTER SCB_IRQ");
      play("first", "response with another ID", "SCB_STRAY SCB_MISSING SCB_REGISTER SCB_IRQ");
      play("first", "response is an error", "SCB_RESP");
      play("first", "two responses", "SCB_STRAY");
      play("first", "bank never opened", "SCB_BANK SCB_EARLY SCB_MISSING SCB_REGISTER SCB_IRQ");
      play("first", "unknown command", "SCB_COMMAND SCB_BANK SCB_EARLY SCB_MISSING SCB_REGISTER SCB_IRQ");
      play("first", "another row", "SCB_REASON SCB_COMMAND_STRAY SCB_EARLY SCB_MISSING SCB_REGISTER SCB_IRQ");
      play("first", "own MRS", "SCB_COMMAND");
      play("first", "row that the memory lacks", "SCB_COMMAND SCB_REASON SCB_COMMAND_STRAY SCB_EARLY SCB_MISSING SCB_REGISTER SCB_IRQ");
      play("first", "ACTIVATE of an open bank", "SCB_BANK SCB_REGISTER");
      play("first", "WRITE before its data", "SCB_REASON SCB_EARLY SCB_MISSING SCB_REGISTER SCB_IRQ");
      play("first", "line never written", "SCB_MISSING SCB_REGISTER SCB_IRQ");
      play("first", "another column", "SCB_COMMAND_STRAY SCB_MISSING SCB_REGISTER SCB_IRQ");
      play("first", "wrong byte to the DRAM", "SCB_WRDATA");
      play("first", "mask lost", "SCB_WRDATA");
      play("first", "written twice", "SCB_DUPLICATE SCB_REGISTER");
      play("first", "read data before its READ", "SCB_EARLY");
      play("first", "line never read", "SCB_EARLY SCB_MISSING SCB_REGISTER SCB_IRQ");
      play("first", "read twice", "SCB_DUPLICATE SCB_REGISTER");
      play("first", "two responses with one ID change places", "SCB_DATA SCB_LAST");
      play("first", "wrong byte read", "SCB_DATA");
      play("first", "byte without a strobe differs", "");
      play("first", "RLAST too early", "SCB_LAST");
      play("first", "beat with another ID", "SCB_STRAY SCB_DATA SCB_MISSING SCB_REGISTER SCB_IRQ");
      play("first", "RLAST missing", "SCB_LAST");
      play("first", "RRESP is an error", "SCB_RESP");
      play("first", "burst never ends", "SCB_MISSING SCB_REGISTER SCB_IRQ");
      scoreboard.burst_deadline = 10;
      play("first", "legal, a burst ends at its deadline", "");
      play("first", "a burst ends after its deadline", "SCB_DEADLINE");
      scoreboard.burst_deadline = 20000;
      play("first", "one beat too many", "SCB_STRAY");
      play("first", "STAT_WR one short", "SCB_REGISTER");
      play("first", "STAT_RD one more", "SCB_REGISTER");
      play("first", "PRECHARGE without a reason", "SCB_REASON");
      play("first", "REFRESH that is not due", "SCB_REFRESH SCB_BANK SCB_REGISTER SCB_IRQ");
      play("first", "address taken after the disable", "SCB_READY SCB_REGISTER SCB_IRQ");
      play("first", "command after the end of the work", "SCB_COMMAND");
      play("first", "not busy after a disable", "SCB_REGISTER");
      play("first", "no interrupt for IDLE", "SCB_IRQ");
      play("first", "interrupt too early", "SCB_IRQ");
      play("first", "legal, IDLE as late as it may be", "");
      play("first", "IDLE too late", "SCB_IRQ");
      play("first", "busy after the end of the work", "SCB_REGISTER");
      play("first", "INT_STATUS without IDLE", "SCB_REGISTER");
      play("first", "counter not cleared", "SCB_REGISTER");
      play("first", "STAT_CYCLES not cleared", "SCB_REGISTER");
      play("first", "PREADY is 0", "SCB_APB");
      play("first", "PRDATA outside an access", "SCB_APB");
      play("first", "PRDATA in a write", "SCB_APB");
      play("first", "X on ARREADY", "SCB_UNKNOWN");
      play("first", "BVALID without a write", "SCB_STRAY");
      play("first", "write address taken after the disable", "SCB_READY SCB_REGISTER SCB_IRQ");
      play("first", "test ends in the data of a WRITE", "SCB_MISSING");
      play("first", "legal, software command in the fourth cycle", "");
      play("first", "legal, responses with two IDs mixed", "");
      play("first", "legal, busy for 4 more cycles", "");
      play("first", "legal, counted 3 cycles early", "");
      play("first", "counted 4 cycles early", "SCB_REGISTER");
      play("first", "legal, counted 3 cycles late", "");
      play("first", "counted 4 cycles late", "SCB_REGISTER");
      play("refused", "", "");
      play("refused", "data in a refused read", "SCB_DATA");
      play("refused", "refused read too short", "SCB_LAST SCB_MISSING");
      play("refused", "refused read answered with OKAY", "SCB_RESP");
      play("refused", "command for a refused read", "SCB_REASON");
      play("refused", "AXI_ERR too late", "SCB_IRQ");
      play("refused", "ERR_INFO with another ID", "SCB_REGISTER");
      play("refused", "ERR_ADDR rounded", "SCB_REGISTER");
      play("refused", "SLVERR for DECERR", "SCB_RESP");
      play("refused", "OVERFLOW missing", "SCB_REGISTER");
      play("refused", "write before the read in the log", "SCB_REGISTER");
      play("refused", "AXI_ERR too early", "SCB_IRQ");
      play("refused", "legal, AXI_ERR one cycle earlier", "");
      play("refused", "no AXI_ERR for a write", "SCB_IRQ");
      play("order", "", "");
      play("order", "read passes an answered write", "SCB_ORDER");
      play("order", "write passes a finished read", "SCB_ORDER SCB_EARLY");
      play("order", "beat in the cycle of its READ", "SCB_EARLY");
      play("order", "one pass too many", "SCB_PASS");
      play("order", "ACTIVATE without a PRECHARGE", "SCB_BANK");
      play("order", "legal, read before an open write", "");
      play("order", "legal, read after an open write", "");
      play("order", "old value after the WRITE", "SCB_DATA");
      play("refresh", "", "");
      play("refresh", "debt too early", "SCB_REGISTER");
      play("refresh", "debt missing", "SCB_REGISTER");
      play("refresh", "REFRESH before the debt", "SCB_REFRESH SCB_REGISTER");
      play("refresh", "REFRESH counted, not sent", "SCB_REGISTER SCB_REFRESH_TIME SCB_URGENT");
      play("refresh", "STAT_REF not counted", "SCB_REGISTER");
      play("refresh", "legal, debt retired 3 cycles before its REFRESH", "");
      play("refresh", "debt retired 4 cycles before its REFRESH", "SCB_REGISTER");
      play("refresh", "legal, debt retired in the cycle of its REFRESH", "");
      play("refresh", "debt retired after its REFRESH", "SCB_REGISTER");
      play("refresh", "legal, REFRESH in the last slot of 40 idle cycles", "");
      play("refresh", "REFRESH after 40 idle cycles", "SCB_REFRESH_TIME");
      play("refresh", "idle with an open row, and no REFRESH", "SCB_REFRESH_TIME");
      play("refresh", "write without its data, and no REFRESH", "SCB_REFRESH_TIME");
      play("refresh", "legal, urgent REFRESH in the last slot of 40 cycles", "");
      play("refresh", "urgent REFRESH after 40 cycles", "SCB_REFRESH_TIME");
      play("refresh", "urgent refresh forgotten", "SCB_REFRESH_TIME SCB_REASON SCB_URGENT SCB_REGISTER");
      play("refresh", "legal, READ in the second cycle of an urgent refresh", "");
      play("refresh", "READ in the third cycle of an urgent refresh", "SCB_URGENT");
      play("refresh", "REFRESH with an open bank", "SCB_BANK");
      play("refresh", "PRECHARGE, and no REFRESH", "SCB_REASON");
      play("refresh", "request before the REFRESH", "SCB_REASON");
      play("late", "", "");
      play("late", "REF_LATE missing", "SCB_IRQ");
      play("late", "REF_LATE too early", "SCB_IRQ");
      play("late", "REF_LATE too late", "SCB_IRQ");
      play("late", "legal, REF_LATE in the first cycle of the debt", "");
      play("late", "debt above 9", "SCB_REGISTER");
      play("late", "lost refresh in the debt", "SCB_REGISTER");
      play("late", "legal, REFRESH in the last slot of 40 cycles after TRFC", "");
      play("late", "REFRESH after 40 cycles from the end of TRFC", "SCB_REFRESH_TIME");
      play("limits", "", "");
      play("limits", "ARREADY with 8 reads open", "SCB_READY");
      play("limits", "AWREADY with 8 writes open", "SCB_READY");
      play("limits", "WREADY without a burst", "SCB_READY");
      play("reset", "", "");
      play("reset", "ARREADY after a reset", "SCB_RESET");
      play("reset", "answer to a burst before the reset", "SCB_STRAY");
      play("reset", "CTRL keeps its value", "SCB_REGISTER");
      for (int k = 1; k <= 4; k++) play("reset", $sformatf("legal, a reset %0d cycles after a write to SW_CMD", k), "");
      play("reset", "no command, and a reset 5 cycles after the write to SW_CMD", "SCB_SW_CMD");
      play("clear", "", "");
      play("clear", "legal, a REFRESH counts after a clear in the next cycle", "");
      play("clear", "a REFRESH counts after a clear 2 cycles later", "SCB_REGISTER");
      play("clear", "legal, a clear takes a REFRESH that comes 4 cycles later", "");
      play("clear", "a clear takes a REFRESH that comes 5 cycles later", "SCB_REGISTER");
      play("again", "", "");
      play("again", "request before the REFRESH, after an enable", "SCB_REASON");
      play("reads", "", "");
      play("reads", "legal, counted in both reads", "");
      play("reads", "legal, counted in neither read", "");
      play("reads", "a counter goes back", "SCB_REGISTER");
      play("reads", "legal, the fewest busy cycles", "");
      play("reads", "STAT_CYCLES goes back", "SCB_REGISTER");
      play("reads", "STAT_CYCLES goes on after its last cycle", "SCB_REGISTER");
      play("reads", "legal, a clear leaves the count of the cycle before", "");
      play("reads", "a clear leaves a count that has shown", "SCB_REGISTER");
      play("both", "", "");
      for (int k = 0; k < 8; k++) play("both", $sformatf("irq is %0d, and INT_STATUS is %0d in the same cycle", k / 4, k % 4), (k / 4 == 1) == (k % 4 > 0) ? "" : "SCB_REGISTER");
      for (int k = 0; k < 4; k++) play("both", $sformatf("irq was 1, and INT_STATUS is %0d after INT_ENABLE has become 0", k), k inside {1, 2} ? "" : "SCB_REGISTER");
      play("w1c", "", "");
      play("w1c", "AXI_ERR returns after its only event was cleared", "SCB_IRQ SCB_REGISTER");
      play("w1c", "legal, late set meets the clear", "");
      play("w1c", "legal, another error at the clear", "");
      play("w1c", "legal, the bit was high already", "");
      play("w1c", "legal, a read and a write split across the clear", "");
      play("passes", "", "");
      play("passes", "a write is passed by a write and by the read behind it", "SCB_PASS");
      play("passes", "the same, and AXI has the order", "SCB_PASS");
      play("passes", "legal, any order of a read and a write with MAX_PASS 0", "");
      play("passes", "legal, one order of three keeps the limit", "");
      play("passes", "no order keeps the limit", "SCB_PASS");
      play("passes", "legal, a later READ settles an earlier pass", "");
      play("passes", "a later READ settles an earlier pass", "SCB_PASS");
      check_wrap();
      check_orders();
      play("speed", "", "");
      play("speed", "a setting is not the reset value", "PERF_CONDITIONS");
      play("speed", "a gap in the addresses", "PERF_CONDITIONS");
      play("speed", "an ID out of turn", "PERF_CONDITIONS");
      play("speed", "the PHY is early", "PERF_CONDITIONS");
      play("speed", "a gap in the write addresses", "PERF_CONDITIONS");
      play("speed", "a write ID out of turn", "PERF_CONDITIONS");
      play("speed", "a REFRESH", "PERF_CONDITIONS SCB_REFRESH SCB_BANK");
      play("speed", "a reset", "PERF_CONDITIONS");
      play("speed", "a refused burst", "PERF_CONDITIONS");
      play("speed", "the PHY is late", "PERF_CONDITIONS");
      play("speed", "a gap in the data", "PERF_CONDITIONS");
      play("speed", "BREADY is 0", "PERF_CONDITIONS");
      play("speed", "RREADY is 0", "PERF_CONDITIONS");
      play("speed", "the writes did not come", "PERF_CONDITIONS");
    endtask

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      reset();
      all_parts();
      phase.drop_objection(this);
    endtask

    virtual function void report_phase(uvm_phase phase);
      $display("CHECKS %0d", checks);
    endfunction
  endclass

  initial run_test("test");
endmodule
