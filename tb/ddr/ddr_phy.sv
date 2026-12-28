// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// A model of the PHY without training. It turns the four slots of a cycle into pins, and the pins back into lines
// (sections 2.4 and 9.3 of the specification).
//
// CK rises for a slot 3 DRAM clocks after the beginning of the slot at the PHY interface, for commands and data alike. A
// command changes half a clock before that edge. The strobes of a WRITE have their edges with those of CK, and its data
// changes a quarter of a clock before them. The model reads the interface in the middle of a cycle, because a line could not
// go back one cycle after its last slot otherwise. It takes what has stood there before this moment. What drives the interface
// has to be stable from then to the end of the cycle, and a change exactly in the middle is late.
//
// A line goes back delay_min to delay_max cycles after the cycle with its last read slot. With two different values each line
// gets a random delay between them, and waits longer only for the line before it. With a delay of 1 the line appears within
// its cycle, as soon as the DRAM has sent it. With a longer one it is there from the beginning of the cycle.
//
// A reset of the block empties the PHY at the same edge. Its pins then have the values that the block has after a reset. CK
// runs on, and also runs before the first reset, once two edges of clk have shown its period.
//
// Reports go through $error and begin with one of these labels:
//   PHY_CLOCK    the period of clk has changed
//   PHY_LATE     the interface changed in the second half of a cycle, also if it changed back. The next edge of clk brings the report.
//                Bits that a command leaves open may change between 0 and 1, but not to X or Z
//   PHY_PIN      phy_reset_n, phy_cke, phy_cs_n or an enable is X or Z
//   PHY_SETTING  delay_min or delay_max is out of range
//   PHY_SLOTS    phy_rddata_en was 1 for a number of slots that makes no whole line
//   PHY_STROBE   the DRAM sent no strobe while phy_rddata_en was 1. The bytes are X
module ddr_phy #(
  parameter int DELAY_MIN = 2,            // 1 to 16 cycles. Section 7.1 of the specification measures with 2
  parameter int DELAY_MAX = 2
) (
  dfi_if  dfi,
  ddr4_if pins
);
  timeunit 1ps;                           // so $time is a whole number of ps
  timeprecision 1ps;

  int delay_min = DELAY_MIN, delay_max = DELAY_MAX;   // settings, which the bench may change at any time

  // For the bench to look at
  int unsigned reports = 0;               // calls of $error
  int unsigned lines = 0;                 // lines that went back since the last reset

  function automatic void report(input string label, input string text);
    reports++;
    $error("%s: %s", label, text);
  endfunction

  // Every edge at the pins is counted from the last edge of clk, in 16 steps of a cycle. So the rounding to 1 ps never adds
  // up, and CK has exactly four periods in each cycle. Half a ps is rounded up: with 3333 ps the middle of a cycle is at 1666.5,
  // and the PHY may not read before it. All times are whole ps and never real numbers, which become less exact the later it is.
  // Time 0 is a time like any other, so NEVER says that something has not happened yet
  localparam longint NEVER = -1;
  longint start = NEVER, period = 0;

  function automatic longint now_ps();
    return longint'($time);
  endfunction

  function automatic longint after_steps(input int number);     // ps from the edge of clk to a step
    return (period * number + 8) / 16;
  endfunction

  bit      was_reset = 1'b0;              // before the first reset the outputs of the block mean nothing
  bit      quiet = 1'b1;                  // this cycle has begun with a reset

  // The slots --------------------------------------------------------------------------------------------

  typedef struct packed {
    logic        reset_n, cke, cs_n, act_n, bg;
    logic [1:0]  ba;
    logic [16:0] a;
    logic        wr;                      // the slot has write data
    logic [31:0] data;
    logic [3:0]  mask;
    logic        rd;                      // the slot has read data
  } slot_t;
  localparam slot_t QUIET = '{cs_n: 1'b1, act_n: 1'b1, default: '0};     // a slot after a reset

  slot_t held [4];                        // the slots of the cycle that was read last
  slot_t past, here, ahead;               // the slot of the CK period before, of this one, and of the next one

  function automatic slot_t slot_of(input int phase);
    automatic slot_t s;
    s.reset_n = dfi.phy_reset_n;
    s.cke     = dfi.phy_cke;
    s.cs_n    = dfi.phy_cs_n[phase];
    s.act_n   = dfi.phy_act_n[phase];
    s.bg      = dfi.phy_bg[phase];
    s.ba      = dfi.phy_ba[2 * phase +: 2];
    s.a       = dfi.phy_a[17 * phase +: 17];
    s.wr      = dfi.phy_wrdata_en[phase];
    s.data    = dfi.phy_wrdata[32 * phase +: 32];
    s.mask    = dfi.phy_wrdata_mask[4 * phase +: 4];
    s.rd      = dfi.phy_rddata_en[phase];
    return s;
  endfunction

  // What a slot does not specify means nothing, and may change at any time: the rest of a slot without a command or data, and
  // with a command the bits that the table of section 2.4 leaves open. But these bits still have to be 0 or 1, and x ^ x is X
  function automatic slot_t meaning(input slot_t s);
    if (s.wr === 1'b0) {s.data, s.mask} = '0;
    if (s.cs_n === 1'b1) {s.act_n, s.bg, s.ba, s.a} = '0;
    else if (s.act_n === 1'b1) case (s.a[16:14])
      3'd1: {s.bg, s.ba, s.a[13:0]} ^= {s.bg, s.ba, s.a[13:0]};           // REFRESH
      3'd2: begin                                                         // PRECHARGE. Bit 10 chooses all banks
        {s.a[13:11], s.a[9:0]} ^= {s.a[13:11], s.a[9:0]};
        if (s.a[10] === 1'b1) {s.bg, s.ba} ^= {s.bg, s.ba};
      end
      3'd6: {s.bg, s.ba, s.a[13:11], s.a[9:0]} ^= {s.bg, s.ba, s.a[13:11], s.a[9:0]};        // ZQCL
      default: ;
    endcase
    return s;
  endfunction

  // A moment is one time of the simulation, in which a signal may change more than once. What counts is what it leaves behind:
  // a change that is undone in the same moment has no width and is none. So each change brings a look after all else that is
  // planned, a later change of this moment brings another one, and the last look holds
  slot_t    stands [4];                   // the interface at the last look
  longint   looked_at = 0;
  bit       look = 1'b0;
  bit       watching = 1'b0;              // from the middle of a cycle to the next edge of clk nothing with a meaning may change
  bit [3:0] differs = '0;                 // the phases that the last look found changed since the middle
  bit [3:0] late = '0;                    // the same for all moments of this cycle that are over, and the first such moment
  longint   late_at = 0;

  function automatic void end_moment();
    if (late == 0) late_at = looked_at;
    late |= differs;
    differs = '0;
  endfunction

  initial look <= 1'b1;
  always @(dfi.phy_reset_n, dfi.phy_cke, dfi.phy_cs_n, dfi.phy_act_n, dfi.phy_bg, dfi.phy_ba, dfi.phy_a,
           dfi.phy_wrdata_en, dfi.phy_wrdata, dfi.phy_wrdata_mask, dfi.phy_rddata_en) look <= !look;
  always @(look) begin
    if (looked_at < now_ps()) end_moment();
    looked_at = now_ps();
    for (int phase = 0; phase < 4; phase++) begin
      stands[phase] = slot_of(phase);
      differs[phase] = watching && meaning(stands[phase]) !== meaning(held[phase]);
    end
  end

  // At an edge of clk. The values of the next cycle come in this same moment, maybe before this process runs, and are not late
  function automatic void end_watch();
    if (looked_at < now_ps()) end_moment();
    if (late != 0)
      report("PHY_LATE", $sformatf("the phases %b changed in the second half of the cycle, %0d ps after its beginning", late, late_at - start));
    late = '0;
    differs = '0;
    watching = 1'b0;
  endfunction

  // In the middle of a cycle. The looks at the changes of this moment are still to come, so stands has what was there before
  task automatic read_interface();
    automatic logic [3:0] cs_n, wr, rd;
    for (int phase = 0; phase < 4; phase++) begin
      held[phase] = quiet ? QUIET : stands[phase];
      {cs_n[phase], wr[phase], rd[phase]} = {held[phase].cs_n, held[phase].wr, held[phase].rd};
    end
    watching = !quiet;
    if ($isunknown({held[0].reset_n, held[0].cke, cs_n, wr, rd}))
      report("PHY_PIN", $sformatf("RESET_n %b, CKE %b, CS_n %b, phy_wrdata_en %b, phy_rddata_en %b", held[0].reset_n, held[0].cke, cs_n, wr, rd));
  endtask

  // The pins ---------------------------------------------------------------------------------------------

  logic [15:0] dq_out;
  logic        dq_on = 1'b0, dqs_on = 1'b0, dqs_out = 1'b0;
  assign pins.dq    = dq_on ? dq_out : 'z;
  assign pins.dqs_t = dqs_on ? {2{dqs_out}} : 'z;
  assign pins.dqs_c = dqs_on ? {2{!dqs_out}} : 'z;

  function automatic void drive_command(input slot_t s);
    pins.reset_n = s.reset_n;
    pins.cke     = s.cke;
    pins.cs_n    = s.cs_n;
    pins.act_n   = s.act_n;
    pins.bg      = s.bg;
    pins.ba      = s.ba;
    pins.a       = s.a;
  endfunction

  // The strobes of the DRAM have their edges with those of the data, so the PHY takes the data a quarter of a clock later.
  // An edge goes from one level to the other at one time. A strobe that comes out of Z or X, as the preamble does, is none
  wire [1:0]   dqs_1 = {pins.dqs_t[1] === 1'b1 && pins.dqs_c[1] === 1'b0, pins.dqs_t[0] === 1'b1 && pins.dqs_c[0] === 1'b0};
  wire [1:0]   dqs_0 = {pins.dqs_t[1] === 1'b0 && pins.dqs_c[1] === 1'b1, pins.dqs_t[0] === 1'b0 && pins.dqs_c[0] === 1'b1};
  bit [1:0]    rose, fell;                // an edge has come in this period of CK
  logic [15:0] rise_dq, fall_dq;
  for (genvar i = 0; i < 2; i++) begin : strobe
    bit      was_1 = 1'b0, was_0 = 1'b0, take_rise = 1'b0, take_fall = 1'b0;
    longint  lost = NEVER;                // when the pair lost its level
    always @(dqs_1[i], dqs_0[i]) begin
      if (!dqs_1[i] && !dqs_0[i]) lost = now_ps();
      else begin
        if (lost != NEVER && lost != now_ps()) {was_1, was_0} = 2'b00;
        if (dqs_1[i] && was_0) take_rise <= #(after_steps(1) * 1ps) !take_rise;
        if (dqs_0[i] && was_1) take_fall <= #(after_steps(1) * 1ps) !take_fall;
        was_1 = dqs_1[i];
        was_0 = dqs_0[i];
        lost = NEVER;
      end
    end
    always @(take_rise) begin rise_dq[8 * i +: 8] = pins.dq[8 * i +: 8]; rose[i] = 1'b1; end
    always @(take_fall) begin fall_dq[8 * i +: 8] = pins.dq[8 * i +: 8]; fell[i] = 1'b1; end
  end

  // The lines --------------------------------------------------------------------------------------------

  int unsigned  cycle = 0, last_due = 0;
  logic [127:0] line;                     // the line that is coming in, its slots so far, and its bytes without a strobe
  int           slots = 0, lost_bytes = 0;
  logic [127:0] line_q [$];               // whole lines on their way back, and the cycle in which each goes to the block
  int unsigned  due_q [$];

  // Half a slot of read data: the first or the second transfer
  function automatic void take_read(input bit second, input bit [1:0] strobed, input logic [15:0] dq);
    for (int i = 0; i < 2; i++) begin
      line[32 * slots + 16 * second + 8 * i +: 8] = strobed[i] ? dq[8 * i +: 8] : 'x;
      lost_bytes += int'(!strobed[i]);
    end
  endfunction

  function automatic void end_slot();
    automatic int unsigned due;
    if (past.rd !== 1'b1) begin
      if (slots != 0) report("PHY_SLOTS", $sformatf("phy_rddata_en was 1 for %0d slots after the last whole line", slots));
      slots = 0;
      lost_bytes = 0;
      return;
    end
    slots++;
    if (slots < 4) return;
    slots = 0;
    if (lost_bytes > 0) report("PHY_STROBE", $sformatf("the DRAM sent no strobe for %0d bytes of a line", lost_bytes));
    lost_bytes = 0;
    if (delay_min < 1 || delay_max > 16 || delay_min > delay_max) report("PHY_SETTING", $sformatf("delays from %0d to %0d", delay_min, delay_max));
    due = cycle - 1 + $urandom_range(delay_max, delay_min);     // the period of CK for each slot ends in the cycle after that of the slot
    if (due <= last_due) due = last_due + 1;
    last_due = due;
    line_q.push_back(line);
    due_q.push_back(due);
  endfunction

  task automatic return_line();
    if (due_q.size() == 0 || due_q[0] > cycle) return;
    dfi.phy_rddata <= line_q.pop_front();
    dfi.phy_rddata_valid <= 1'b1;
    void'(due_q.pop_front());
    lines++;
  endtask

  // The clock --------------------------------------------------------------------------------------------

  task automatic flush();
    held = '{default: QUIET};
    past = QUIET;
    here = QUIET;
    ahead = QUIET;
    drive_command(QUIET);
    pins.dm_n = 2'b11;
    {dq_on, dqs_on} = 2'b00;
    line_q.delete();
    due_q.delete();
    slots = 0;
    lost_bytes = 0;
    lines = 0;
  endtask

  task automatic step(input int number);
    case (number % 4)
      0: begin                            // CK rises for the next slot, whose write data has its first strobe
        if (number == 8) read_interface();
        past = here;
        here = ahead;
        ahead = held[(number / 4 + 2) % 4];
        pins.ck_t = 1'b1;
        pins.ck_c = 1'b0;
        dqs_out = here.wr === 1'b1;
        dqs_on = here.wr === 1'b1 || ahead.wr === 1'b1;         // the clock before the data is the preamble, with the strobe at 0
        if (past.rd === 1'b1) take_read(1'b1, fell, fall_dq);
        fell = 2'b00;
        end_slot();
        return_line();
      end
      1: if (here.wr === 1'b1) begin      // the second transfer
        dq_out = here.data[31:16];
        pins.dm_n = ~here.mask[3:2];
      end
      2: begin                            // CK falls
        pins.ck_t = 1'b0;
        pins.ck_c = 1'b1;
        dqs_out = 1'b0;
        if (here.rd === 1'b1) take_read(1'b0, rose, rise_dq);
        rose = 2'b00;
        drive_command(ahead);
      end
      default: begin                      // the first transfer of the next slot
        dq_on = ahead.wr === 1'b1;
        dq_out = ahead.data[15:0];
        pins.dm_n = dq_on ? ~ahead.mask[1:0] : 2'b11;
      end
    endcase
  endtask

  initial begin
    pins.ck_t = 1'b0;
    pins.ck_c = 1'b1;
    pins.odt = 1'b0;
    dfi.phy_rddata_valid = 1'b0;
    flush();
  end

  always @(posedge dfi.clk) begin
    automatic longint now = now_ps();
    end_watch();
    if (period > 0 && !quiet && (now - start > period + 2 || now - start < period - 2))
      report("PHY_CLOCK", $sformatf("a period of %0d ps after one of %0d ps", now - start, period));
    if (start != NEVER) period = now - start;
    start = now;
    cycle++;
    was_reset |= dfi.rst_n === 1'b0;
    quiet = !was_reset || dfi.rst_n !== 1'b1;
    dfi.phy_rddata_valid <= 1'b0;
    dfi.phy_rddata <= 'x;
    if (quiet) flush();
    if (period > 0) for (int i = 0; i < 16; i++) begin
      if (i > 0) #((after_steps(i) - after_steps(i - 1)) * 1ps);
      step(i);
    end
  end
endmodule
