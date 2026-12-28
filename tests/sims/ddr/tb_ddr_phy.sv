// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The models of the PHY and of the DRAM together. This bench stands in the place of the controller: it plans commands for the
// slots of the PHY interface, keeps the limits of section 5.3 between them, and knows what each READ has to return. It compares
//
//   - each line that comes back, the cycle in which it does, and the order,
//   - the pins with the slots, in each clock of the DRAM, and the times of CK,
//   - the content of the DRAM with its own, through the back door.
//
// With FAULTS at 0 all pairs of CL and CWL come up that the mode registers can encode with CWL up to CL (item INIT-05), with
// the delays 1, 2, 7 and 16 and a changing one (item PHY-04), and resets at any time. The outputs of the controller move until
// just before the middle of some cycles, and those that mean nothing move at any time (section 2.4). With FAULTS at 1 the bench
// plays a controller with a mistake in each part. "PART" lines say which reports of the models have to come until the next one.
module tb;
  timeunit 1ps;                                    // so $time is a whole number of ps, however late it is
  timeprecision 1ps;
  import ddr_pkg::*;
  parameter int PERIOD = 5000;                     // of clk, in ps: 5000 for DDR4-1600, 3332 or 3333 for DDR4-2400
  parameter int PAIRS  = 90;                       // how many pairs of CL and CWL
  parameter int BURSTS = 50;                       // for each of them
  parameter int RESETS = 40;
  parameter bit FAULTS = 1'b0;
  parameter int START  = 0;                        // ms before clk begins. A late cycle has the same edges as an early one
  parameter bit AT_ONCE = 1'b0;                    // clk begins with its rising edge, and not with the half of a cycle before it
  localparam bit FAST = PERIOD < 4000;

  logic clk = 1'b0, rst_n = !FAULTS;               // with FAULTS the first edge of clk takes a reset
  int   period = PERIOD;                           // only the last mistake changes it
  initial begin
    if (START > 0) #(START * 1ms);
    if (AT_ONCE) begin
      clk <= 1'b1;                                 // at time 0 all processes wait for it by then
      #((period - period / 2) * 1ps) clk = 1'b0;
    end
    forever begin
      #(period / 2 * 1ps) clk = 1'b1;
      #((period - period / 2) * 1ps) clk = 1'b0;
    end
  end
  dfi_if   dfi (.clk(clk), .rst_n(rst_n));
  ddr4_if  pins ();
  ddr_phy  phy (.dfi(dfi), .pins(pins));
  ddr_dram dram (.pins(pins));

  int checks = 0;
  function automatic void check(input bit ok, input string what);
    checks++;
    if (!ok) $error("TB: %s", what);
  endfunction

  // The settings: section 5.3 of the specification, by hand ----------------------------------------------

  localparam limits_t SLOW_LIMITS = '{trcd: 11, trp: 11, tras: 28, trtp: 6, trc: 39, twr: 12, trfc: 280, trrd_s: 5, trrd_l: 6, tfaw: 28, tccd_l: 5,
    twtr_s: 2, twtr_l: 6, trtw: 8, cl: 11, cwl: 9, trefi: 1560, row_bits: 16, txpr: 288, tmrd: 8, tmod: 24, tzqinit: 1024, tdllk: 597};
  localparam limits_t FAST_LIMITS = '{trcd: 17, trp: 17, tras: 39, trtp: 9, trc: 56, twr: 18, trfc: 421, trrd_s: 7, trrd_l: 8, tfaw: 36, tccd_l: 6,
    twtr_s: 3, twtr_l: 9, trtw: 11, cl: 17, cwl: 12, trefi: 2340, row_bits: 16, txpr: 433, tmrd: 8, tmod: 24, tzqinit: 1024, tdllk: 768};
  // The bits 12, 6, 5, 4 and 2 of MR0 for CL 9 to 24, and the values that MR2 can give to CWL
  localparam bit [4:0] CL_CODE [16] = '{0, 1, 2, 3, 4, 5, 6, 7, 13, 8, 14, 9, 15, 10, 12, 11};
  localparam int       CWL_OF [8] = '{9, 10, 11, 12, 14, 16, 18, 20};
  localparam int       ORDER [7] = '{3, 6, 5, 4, 2, 1, 0};

  limits_t   t;                                    // what the controller believes. cl and cwl may be wrong on purpose
  bit [13:0] mr [7];

  function automatic void settings(input int cl, input int cwl_code);
    automatic bit [4:0] code = CL_CODE[cl - 9];
    t = FAST ? FAST_LIMITS : SLOW_LIMITS;
    t.cl = cl;
    t.cwl = CWL_OF[cwl_code];
    t.trtw = cl - t.cwl + 6;
    mr = FAST ? '{14'h0964, 14'h0001, 14'h0018, 14'h0000, 14'h0000, 14'h0400, 14'h0800}
              : '{14'h0310, 14'h0001, 14'h0000, 14'h0000, 14'h0000, 14'h0400, 14'h0400};
    mr[0] = (mr[0] & ~14'h1074) | {1'b0, code[4], 5'd0, code[3:1], 1'b0, code[0], 2'd0};
    mr[2] = 14'(cwl_code << 3);
  endfunction

  // The interface ----------------------------------------------------------------------------------------

  localparam int SIZE = 4096;                      // slots that the bench can remember and plan
  typedef struct packed {
    logic        reset_n, cke, cs_n, act_n;
    logic [2:0]  bank;
    logic [16:0] a;
    logic        wr;
    logic [31:0] data;
    logic [3:0]  mask;
    logic        rd;
  } slot_t;
  // Without a command or data the other signals are not specified, so they are X here
  localparam slot_t DES = '{reset_n: 1'b0, cke: 1'b0, cs_n: 1'b1, act_n: 1'bx, bank: 'x, a: 'x, wr: 1'b0, data: 'x, mask: 'x, rd: 1'b0};
  slot_t tape [SIZE];
  int    cycle = 0, first_cycle = 1 << 30;         // rising edges of clk, and the first one after the last reset
  logic  want_reset_n = 1'b0, want_cke = 1'b0;     // phy_reset_n and phy_cke from the next cycle on
  logic  want_reset_n_now = 1'b0, want_cke_now = 1'b0;         // and in this one

  task automatic drive(input int from);
    for (int p = 0; p < 4; p++) begin
      automatic slot_t s = tape[(from + p) % SIZE];
      dfi.phy_cs_n[p]              <= s.cs_n;
      dfi.phy_act_n[p]             <= s.act_n;
      dfi.phy_bg[p]                <= s.bank[2];
      dfi.phy_ba[2 * p +: 2]       <= s.bank[1:0];
      dfi.phy_a[17 * p +: 17]      <= s.a;
      dfi.phy_wrdata_en[p]         <= s.wr;
      dfi.phy_wrdata[32 * p +: 32] <= s.data;
      dfi.phy_wrdata_mask[4 * p +: 4] <= s.mask;
      dfi.phy_rddata_en[p]         <= s.rd;
    end
  endtask

  // What waits for its line: the line, the cycle with its last slot, and whether the bench knows every byte of it
  typedef struct packed {
    logic [127:0] line;
    int           last;
  } wait_t;
  wait_t waits [$];
  bit    trusting = 1'b1;                          // 0 while the controller has a mistake: lines are counted, not compared
  int    right = 0, wrong = 0, unwritten = 0;       // lines, and those with bytes that nobody has written
  int    delay_seen [18], in_a_row = 0, returned = 0, last_return = 0;
  logic [127:0] last_line;                         // what came back last

  function automatic void take_line();
    automatic wait_t w;
    automatic int delay;
    check(!$isunknown(dfi.phy_rddata_valid), "phy_rddata_valid is unknown");
    if (dfi.phy_rddata_valid !== 1'b1) return;
    check(waits.size() > 0, "a line comes back that nobody waits for");
    if (waits.size() == 0) return;
    w = waits.pop_front();
    delay = cycle - w.last;
    returned++;
    last_line = dfi.phy_rddata;
    unwritten += int'($isunknown(w.line));
    if (dfi.phy_rddata === w.line) right++;
    else wrong++;
    if (trusting) check(dfi.phy_rddata === w.line, $sformatf("a line is %h, and %h was written", dfi.phy_rddata, w.line));
    check(delay >= phy.delay_min && delay <= phy.delay_max, $sformatf("a line comes after %0d cycles", delay));
    if (delay >= 1 && delay <= 16) delay_seen[delay]++;
    if (last_return == cycle - 1) in_a_row++;
    last_return = cycle;
  endfunction

  // The outputs of the block: unknown before the first reset, and as section 3 says after one
  bit known = 1'b0;
  always @(posedge clk) begin
    if (known) take_line();
    cycle++;
    if (!rst_n) begin
      known = 1'b1;
      first_cycle = cycle + 1;
      want_reset_n = 1'b0;
      want_cke = 1'b0;
      foreach (tape[i]) tape[i] = DES;
      waits.delete();
    end
    if (known) begin
      for (int p = 0; p < 4; p++) begin
        tape[(4 * cycle + p) % SIZE].reset_n = want_reset_n;
        tape[(4 * cycle + p) % SIZE].cke = want_cke;
      end
      want_reset_n_now = want_reset_n;
      want_cke_now = want_cke;
      dfi.phy_reset_n <= want_reset_n;
      dfi.phy_cke <= want_cke;
      drive(4 * cycle);
    end
    if (known && !FAULTS) case ($urandom_range(7))
      0, 1: move_early();
      2, 3: move_unused();
      4: move_and_back();
      default: ;
    endcase
  end

  // The first whole ps that is not before the middle of a cycle. With 3333 ps the middle is at 1666.5, so 1666 is still in time
  function automatic int middle();
    return (period + 1) / 2;
  endfunction

  // Each output is wrong for a part of the first half of the cycle, up to 1 ps before the middle. The PHY may use none of it
  int moved_early = 0, moved_unused = 0, moved_back = 0;
  task automatic move_early();
    automatic int from = period * $urandom_range(20, 1) / 100;
    automatic int till = $urandom_range(3) == 0 ? middle() - 1 : period * $urandom_range(49, 21) / 100;
    #(from * 1ps);
    dfi.phy_reset_n = !dfi.phy_reset_n;
    dfi.phy_cke = !dfi.phy_cke;
    dfi.phy_cs_n = ~dfi.phy_cs_n;
    dfi.phy_act_n = 4'($urandom);
    dfi.phy_bg = 4'($urandom);
    dfi.phy_ba = 8'($urandom);
    dfi.phy_a = {$urandom, $urandom, $urandom};
    dfi.phy_wrdata_en = ~dfi.phy_wrdata_en;
    dfi.phy_wrdata = ~dfi.phy_wrdata;
    dfi.phy_wrdata_mask = ~dfi.phy_wrdata_mask;
    dfi.phy_rddata_en = ~dfi.phy_rddata_en;
    #((till - from) * 1ps);
    dfi.phy_reset_n <= want_reset_n_now;
    dfi.phy_cke <= want_cke_now;
    drive(4 * cycle);
    moved_early++;
  endtask

  // Every output changes at any time and changes back in the same moment, as in a circuit without delays
  bit turn = 1'b0;
  task automatic move_and_back();
    #(period * $urandom_range(98, 1) / 100 * 1ps);
    repeat (2) begin
      dfi.phy_reset_n = !dfi.phy_reset_n;
      dfi.phy_cke = !dfi.phy_cke;
      dfi.phy_cs_n = ~dfi.phy_cs_n;
      dfi.phy_act_n = ~dfi.phy_act_n;
      dfi.phy_bg = ~dfi.phy_bg;
      dfi.phy_ba = ~dfi.phy_ba;
      dfi.phy_a = ~dfi.phy_a;
      dfi.phy_wrdata_en = ~dfi.phy_wrdata_en;
      dfi.phy_wrdata = ~dfi.phy_wrdata;
      dfi.phy_wrdata_mask = ~dfi.phy_wrdata_mask;
      dfi.phy_rddata_en = ~dfi.phy_rddata_en;
      turn <= !turn;
      @(turn);
    end
    moved_back++;
  endtask

  // The signals of a slot without a command or without write data are not specified, so they may change up to the end
  task automatic move_unused();
    #(period * $urandom_range(98, 50) / 100 * 1ps);
    for (int p = 0; p < 4; p++) begin
      if (dfi.phy_cs_n[p]) begin
        dfi.phy_act_n[p] = 1'($urandom);
        dfi.phy_bg[p] = 1'($urandom);
        dfi.phy_ba[2 * p +: 2] = 2'($urandom);
        dfi.phy_a[17 * p +: 17] = 17'($urandom);
      end
      if (!dfi.phy_wrdata_en[p]) begin
        dfi.phy_wrdata[32 * p +: 32] = $urandom;
        dfi.phy_wrdata_mask[4 * p +: 4] = 4'($urandom);
      end
    end
    moved_unused++;
  endtask

  // The pins ---------------------------------------------------------------------------------------------

  // A slot stands at the pins 3 clocks later: this is the one constant delay. Slots from before a reset are gone, and the
  // pins are as after one
  longint  clk_time = 0;
  int      clk_edges = 0, ck_edges = 0, pin_checks = 0;
  always @(posedge clk) begin
    // Two edges of clk show the PHY its period, so CK stands still in the first cycle alone
    if (known && clk_edges > 1) check(ck_edges == 4, $sformatf("%0d periods of CK in a cycle", ck_edges));
    clk_edges++;
    ck_edges = 0;
    clk_time = $time;
  end

  always @(posedge pins.ck_t) begin
    automatic int here;
    automatic slot_t s;
    automatic real off;
    #1ps;                                          // the edges of clk and of CK fall on one time. Let both have happened
    ck_edges++;
    off = longint'($time) - 1 - clk_time - (ck_edges - 1) * period / 4.0;        // rounded to 1 ps, and never more than that
    check((off < 1.1 && off > -1.1) || period != PERIOD, $sformatf("CK rises %0d ps after clk", longint'($time) - 1 - clk_time));
    here = 4 * cycle + ck_edges - 1 - 3;
    s = here >= 4 * first_cycle ? tape[here % SIZE] : DES;
    if (known) begin
      pin_checks++;
      check(pins.odt === 1'b0 && pins.ck_c === 1'b0, "ODT is not 0, or CK_c not the opposite of CK_t");
      check(pins.reset_n === s.reset_n && pins.cke === s.cke, "RESET_n or CKE is not that of the slot");
      check(pins.cs_n === s.cs_n, "CS_n is not that of the slot");
      if (!s.cs_n) check({pins.act_n, pins.bg, pins.ba, pins.a} === {s.act_n, s.bank, s.a}, "a command is not that of the slot");
      check(s.wr ? pins.dq === s.data[15:0] && pins.dm_n === ~s.mask[1:0] && pins.dqs_t === 2'b11 && pins.dqs_c === 2'b00
                 : pins.dm_n === 2'b11, "the first transfer of a slot with write data");
      if (!s.wr && here >= 4 * first_cycle && tape[(here + 1) % SIZE].wr)
        check(pins.dqs_t === 2'b00 && pins.dqs_c === 2'b11, "no preamble before write data");
    end
    @(negedge pins.ck_t);
    #1ps;
    if (known && s.wr && here >= 4 * first_cycle)
      check(pins.dq === s.data[31:16] && pins.dm_n === ~s.mask[3:2] && pins.dqs_t === 2'b00 && pins.dqs_c === 2'b11,
            "the second transfer of a slot with write data");
    if (here > 0) tape[(here - 1) % SIZE] = DES;
  end

  // The commands that a device takes from the pins, judged at the edge itself, because a reset clears what the DRAM has counted
  int accepted = 0;
  always @(posedge pins.ck_t) if (pins.reset_n === 1'b1 && pins.cke === 1'b1 && pins.cs_n === 1'b0) accepted++;

  // The plan ---------------------------------------------------------------------------------------------

  // Slots of the last commands. FAR is long ago
  localparam int FAR = 100000;
  int           cursor;                            // no command before this slot
  int           act_at [8], pre_at [8], read_at [8], write_at [8], ref_at, last_act, last_move;
  int           faw [4];                           // the last four ACTIVATEs
  bit   [7:0]   open;
  bit   [15:0]  row_of [8];
  logic [127:0] content [int unsigned];            // by bank, row and bits 9 to 3 of the column

  int phase_seen [10][4], read_cross [4][4], write_cross [4][4], group_seen [2], cl_seen [25], cwl_seen [21];
  int tight_reads = 0, tight_writes = 0, tight_turns = 0, tight_returns = 0, shared_cycles = 0;
  bit drop_mask = 1'b0;                            // a mistake of the controller: the mask of the last slot is 0

  function automatic int most(input int a, input int b);
    return a > b ? a : b;
  endfunction

  function automatic void forget();
    foreach (act_at[i]) begin
      act_at[i] = -FAR; pre_at[i] = -FAR; read_at[i] = -FAR; write_at[i] = -FAR;
    end
    foreach (faw[i]) faw[i] = -FAR;
    ref_at = -FAR;
    last_act = -FAR;
    last_move = -FAR;
    open = '0;
    content.delete();
    cursor = 4 * (cycle + 3);
  endfunction

  // The command goes to the first free slot from at on
  task automatic place(input command_e command, input int at, input logic act_n, input bit [2:0] bank, input bit [16:0] a, output int slot);
    slot = most(at, 4 * (cycle + 2));
    while (!tape[slot % SIZE].cs_n) slot++;
    tape[slot % SIZE].cs_n = 1'b0;
    tape[slot % SIZE].act_n = act_n;
    tape[slot % SIZE].bank = bank;
    tape[slot % SIZE].a = a;
    phase_seen[command][slot % 4]++;
    for (int p = 0; p < 4; p++) if (p != slot % 4 && !tape[(slot / 4 * 4 + p) % SIZE].cs_n) shared_cycles++;
  endtask

  // Do not plan further ahead than the tape remembers
  task automatic pace(input int slot);
    while (slot > 4 * cycle + 200) @(posedge clk);
    #1ps;
  endtask

  task automatic close(input bit [2:0] bank);
    automatic int at = most(most(act_at[bank] + t.tras, read_at[bank] + t.trtp), write_at[bank] + t.cwl + 4 + t.twr);
    place(PRECHARGE, most(at, cursor), 1'b1, bank, {3'd2, 14'($urandom) & 14'h3BFF}, pre_at[bank]);
    open[bank] = 1'b0;
  endtask

  task automatic refresh();
    automatic int at = most(cursor, last_move + 1), slot;
    for (int b = 0; b < 8; b++)
      if (open[b]) at = most(at, most(most(act_at[b] + t.tras, read_at[b] + t.trtp), write_at[b] + t.cwl + 4 + t.twr));
    place(PRECHARGE_ALL, at, 1'b1, 3'($urandom), {3'd2, 14'($urandom) | 14'h0400}, slot);
    for (int b = 0; b < 8; b++) if (open[b]) pre_at[b] = slot;
    open = '0;
    at = slot + t.trp;
    for (int b = 0; b < 8; b++) at = most(at, most(act_at[b] + t.trc, pre_at[b] + t.trp));
    pace(at);
    place(REFRESH, at, 1'b1, 3'($urandom), {3'd1, 14'($urandom)}, ref_at);
    cursor = ref_at + t.trfc;
    pace(cursor);
  endtask

  // One READ or WRITE of a line, with what its bank needs before
  task automatic access(input bit write, input bit [2:0] bank, input bit [15:0] row, input bit [6:0] line, input logic [127:0] data,
                        input bit [15:0] mask, input int rest);
    automatic bit [2:0] other;
    automatic int at, slot;
    automatic int unsigned key = 32'({bank, row, line});
    automatic logic [127:0] now = content.exists(key) ? content[key] : 'x;
    automatic wait_t w;
    if (open[bank] && row_of[bank] != row) close(bank);
    if (!open[bank]) begin
      at = most(most(cursor, pre_at[bank] + t.trp), most(act_at[bank] + t.trc, faw[0] + t.tfaw));
      for (int b = 0; b < 8; b++) if (b != int'(bank)) at = most(at, act_at[b] + (b / 4 == int'(bank[2]) ? t.trrd_l : t.trrd_s));
      place(ACTIVATE, most(at, last_act + 1), 1'b0, bank, {1'b0, row}, slot);
      act_at[bank] = slot;
      last_act = slot;
      faw = '{faw[1], faw[2], faw[3], slot};
      open[bank] = 1'b1;
      row_of[bank] = row;
    end
    at = most(most(cursor, act_at[bank] + t.trcd), last_move + 1);
    for (int b = 0; b < 8; b++) begin
      other = 3'(b);
      if (write) at = most(at, most(write_at[b] + (other[2] == bank[2] ? t.tccd_l : 4), read_at[b] + t.trtw));
      else at = most(at, most(read_at[b] + (other[2] == bank[2] ? t.tccd_l : 4), write_at[b] + t.cwl + 4 + (other[2] == bank[2] ? t.twtr_l : t.twtr_s)));
    end
    place(write ? WRITE : READ, at + rest, 1'b1, bank, {2'b10, !write, 1'b0, 1'b1, 2'b00, line, 3'd0}, slot);
    for (int b = 0; b < 8; b++) begin
      if (write && write_at[b] == slot - 4) tight_writes++;
      if (!write && read_at[b] == slot - 4) tight_reads++;
      if (write && read_at[b] == slot - t.trtw) tight_turns++;
      if (!write && write_at[b] == slot - t.cwl - 4 - t.twtr_s) tight_returns++;
    end
    last_move = slot;
    group_seen[bank[2]]++;
    pace(slot);
    if (write) begin
      write_at[bank] = slot;
      write_cross[slot % 4][t.cwl % 4]++;
      for (int i = 0; i < 4; i++) begin
        tape[(slot + t.cwl + i) % SIZE].wr = 1'b1;
        tape[(slot + t.cwl + i) % SIZE].data = data[32 * i +: 32];
        tape[(slot + t.cwl + i) % SIZE].mask = mask[4 * i +: 4] & ~{4{drop_mask && i == 3}};
      end
      for (int i = 0; i < 16; i++) if (!mask[i]) now[8 * i +: 8] = data[8 * i +: 8];
      content[key] = now;
    end else begin
      read_at[bank] = slot;
      read_cross[slot % 4][t.cl % 4]++;
      for (int i = 0; i < 4; i++) tape[(slot + t.cl + i) % SIZE].rd = 1'b1;
      w.line = now;
      w.last = (slot + t.cl + 3) / 4;
      waits.push_back(w);
    end
  endtask

  function automatic logic [127:0] random_line();
    return {$urandom, $urandom, $urandom, $urandom};
  endfunction

  // Few rows and lines, so that rows change and lines are written again. Most READs go to one of the last lines that were
  // written, and a line that is new gets all its bytes most of the time: an unknown byte says less than a known one
  bit [15:0] some_rows [3];
  bit [25:0] recent [8];
  task automatic traffic(input int number);
    automatic bit [2:0] bank = 3'($urandom);
    automatic bit [15:0] row;
    automatic bit [6:0] line;
    automatic bit write = 1'b1, whole;
    automatic int writes = 0;
    foreach (some_rows[i]) some_rows[i] = 16'($urandom);
    for (int n = 0; n < number; n++) begin
      if ($urandom_range(3) != 0) bank ^= 3'd4;    // mostly the other group, where the distances are the smallest
      if ($urandom_range(3) == 0) bank = 3'($urandom);
      if ($urandom_range(2) == 0) write = !write;
      row = some_rows[$urandom_range(9) == 0 ? $urandom_range(2) : 0];
      line = 7'($urandom_range(3) * 37);
      if (!write && writes > 0 && $urandom_range(9) != 0) begin
        automatic bit group = !bank[2];
        for (int i = 0; i < 6; i++) begin          // rather one in the other group
          {bank, row, line} = recent[$urandom_range(writes > 8 ? 7 : writes - 1)];
          if (bank[2] == group) break;
        end
      end
      whole = content.exists(32'({bank, row, line})) ? $urandom_range(1) == 0 : $urandom_range(9) != 0;
      access(write, bank, row, line, random_line(), whole ? '0 : 16'($urandom), $urandom_range(4) == 0 ? $urandom_range(7) : 0);
      if (write) begin
        recent[writes % 8] = {bank, row, line};
        writes++;
      end
    end
  endtask

  // Until every line is back and all data is at the pins
  task automatic drain();
    automatic int until_cycle = (most(last_move, cursor) + 60) / 4 + 24;
    while (cycle < until_cycle) @(posedge clk);
    #1ps;
    check(waits.size() == 0, $sformatf("%0d lines have not come back", waits.size()));
  endtask

  // The DRAM has what the bench has written, byte by byte
  int compared = 0;
  task automatic compare_content();
    foreach (content[key]) begin
      compared++;
      for (int i = 0; i < 16; i++)
        check(dram.read_byte(key[25], key[24:23], key[22:7], {key[6:0], 3'(i / 2)}, i[0]) === content[key][8 * i +: 8],
              $sformatf("the byte %0d of a line in the DRAM", i));
    end
  endtask

  // The start: section 5.3, with 200 and 500 us cut short --------------------------------------------------

  task automatic start(input int left_out = -1);
    automatic int at, mr0_at = 0, slot;
    forget();
    repeat (20) @(posedge clk);
    #1ps want_reset_n = 1'b1;
    repeat (20) @(posedge clk);
    #1ps want_cke = 1'b1;
    at = 4 * (cycle + 1) + t.txpr + $urandom_range(3);
    foreach (ORDER[i]) if (i != left_out) begin
      pace(at);
      place(MRS, at, 1'b1, 3'(ORDER[i]), {3'd0, mr[ORDER[i]]}, slot);
      if (ORDER[i] == 0) mr0_at = slot;
      at = slot + t.tmrd;
    end
    at = slot + t.tmod;
    pace(at);
    place(ZQCL, at, 1'b1, 3'($urandom), {3'd6, 14'($urandom) | 14'h0400}, slot);
    cursor = most(slot + t.tzqinit, mr0_at + t.tdllk);
    pace(cursor);
  endtask

  task automatic reset(input int cycles);
    #1ps rst_n = 1'b0;
    repeat (cycles) @(posedge clk);
    #1ps rst_n = 1'b1;
  endtask

  // The legal parts --------------------------------------------------------------------------------------

  localparam int DELAYS [5][2] = '{'{1, 1}, '{2, 2}, '{7, 7}, '{16, 16}, '{1, 16}};
  int resets_with_lines = 0, resets_with_writes = 0, short_resets = 0;

  task automatic all_pairs();
    automatic int pair = 0;
    for (int cl = 24; cl >= 9; cl--) for (int code = 0; code < 8; code++) if (CWL_OF[code] <= cl && pair < PAIRS) begin
      @(posedge clk);
      reset($urandom_range(3, 1));
      settings(cl, code);
      phy.delay_min = DELAYS[pair % 5][0];
      phy.delay_max = DELAYS[pair % 5][1];
      pair++;
      cl_seen[cl]++;
      cwl_seen[t.cwl]++;
      start();
      check(dram.cl == cl && dram.cwl == CWL_OF[code], "the latencies of the DRAM");
      traffic(BURSTS / 2);
      refresh();
      traffic(BURSTS - BURSTS / 2);
      drain();
      compare_content();
    end
  endtask

  task automatic random_resets();
    automatic int in_flight;
    for (int n = 0; n < RESETS; n++) begin
      settings(FAST ? 17 : 11, FAST ? 3 : 0);
      phy.delay_min = DELAYS[n % 5][0];
      phy.delay_max = DELAYS[n % 5][1];
      start();
      traffic(20);
      repeat ($urandom_range(40)) @(posedge clk);  // the plan reaches about 50 cycles ahead
      in_flight = 0;
      for (int i = 4 * cycle - 4; i < 4 * cycle + 4; i++) in_flight += int'(tape[i % SIZE].wr);
      resets_with_lines += int'(waits.size() > 0 && waits[0].last < cycle);
      resets_with_writes += int'(in_flight > 0);
      short_resets += int'(n % 3 != 0);
      reset(n % 3 == 0 ? 5 : 1);
      repeat (2) @(posedge clk);
      check(dram.page.size() == 0 && !dram.busy(), "a reset leaves the content of the DRAM");
    end
    start();
    traffic(20);
    drain();
    compare_content();
  endtask

  // One ACTIVATE in each phase, and at last one in all four of them, with a reset at the next edge of clk. The slot of phase 0 is
  // at the pins before this edge. The edge of CK for phase 1 falls on it, and there the reset goes first. The others come later
  int at_the_edge = 0;
  task automatic reset_at_edge();
    automatic int slot, got, arrived, accepted_before;
    @(posedge clk);
    reset(1);
    settings(FAST ? 17 : 11, FAST ? 3 : 0);
    for (int p = 0; p <= 4; p++) begin
      start();
      drain();
      slot = 4 * (cycle + 4);
      for (int i = 0; i < 4; i++) if (p == 4 || p == i) begin
        place(ACTIVATE, slot + i, 1'b0, 3'(i), 17'h08123, got);
        check(got == slot + i, "the slot of an ACTIVATE before a reset");
      end
      accepted_before = accepted;
      arrived = int'(p == 0 || p == 4);
      while (cycle < slot / 4) begin @(posedge clk); #1ps; end
      #(period / 2 * 1ps) rst_n = 1'b0;
      #((period - period / 2 - 2) * 1ps);          // 1 ps before the edge
      check(accepted - accepted_before == arrived && dram.seen[ACTIVATE] == arrived,
            $sformatf("phase %0d: %0d commands arrive before the reset", p, accepted - accepted_before));
      at_the_edge += int'(pins.cs_n === 1'b0 && pins.reset_n === 1'b1 && pins.cke === 1'b1);
      @(posedge clk);
      #1ps rst_n = 1'b1;
      check(accepted - accepted_before == arrived, $sformatf("phase %0d: a command is accepted at the edge that takes the reset", p));
      check(pins.reset_n === 1'b0 && pins.cke === 1'b0 && pins.cs_n === 1'b1, $sformatf("phase %0d: the pins at a reset", p));
      repeat (3) @(posedge clk);
      check(accepted - accepted_before == arrived, $sformatf("phase %0d: a command is accepted after the reset", p));
      check(dram.seen[ACTIVATE] == 0 && dram.open == 0 && !dram.busy(), $sformatf("phase %0d: the DRAM after a reset", p));
    end
  endtask

  // Where each byte lies, with values that come by hand from section 2.4. A model that swaps the bank groups for every command
  // gives each line back right. So the back door looks, and seven places beside the line have other bytes: the place i differs
  // in one bit of the group, bank, row or column. The bytes of the place i begin as E0 to EF, D0 to DF, down to 70 to 7F
  int places = 0;
  task automatic physical_lines();
    localparam bit [25:0] LINE = {3'd1, 16'h8123, 7'h5A};                            // column 0x2D0
    localparam bit [25:0] BESIDE [8] = '{26'h0, 26'h2000000, 26'h0800000, 26'h1000000, 26'h0400000, 26'h0000080, 26'h0000001, 26'h0000040};
    localparam logic [127:0] COUNT = 128'h0F0E0D0C0B0A09080706050403020100;
    automatic bit [25:0] at;
    automatic logic [127:0] want [8];
    @(posedge clk);
    reset(1);
    settings(FAST ? 17 : 11, FAST ? 3 : 0);
    start();
    foreach (BESIDE[i]) begin
      at = LINE ^ BESIDE[i];
      want[i] = COUNT | {16{4'(14 - i), 4'd0}};
      dram.write_line(at[25], at[24:23], at[22:7], {at[6:0], 3'd0}, want[i]);
      content[32'(at)] = want[i];
    end
    for (int n = 0; n < 4; n++) begin
      at = LINE ^ (n == 3 ? 26'h2000000 : 26'h0);
      case (n)
        0: begin access(1'b1, 3'd1, 16'h8123, 7'h5A, COUNT, 16'h0000, 0); want[0] = COUNT; end
        // Each lane keeps a byte and takes one, at the rising and at the falling edge of its strobe
        1: begin access(1'b1, 3'd1, 16'h8123, 7'h5A, 128'hFFFEFDFCFBFAF9F8F7F6F5F4F3F2F1F0, 16'h5AA5, 0); want[0] = 128'hFF0EFD0C0BFA09F807F605F4F302F100; end
        2: access(1'b1, 3'd1, 16'h8123, 7'h5A, '0, 16'hFFFF, 0);
        3: begin access(1'b1, 3'd5, 16'h8123, 7'h5A, 128'h3F3E3D3C3B3A39383736353433323130, 16'hA55A, 0); want[1] = 128'hDF3EDD3C3BDA39D837D635D4D332D130; end
      endcase
      access(1'b0, at[25:23], at[22:7], at[6:0], '0, '0, 0);
      drain();
      check(last_line === (n == 3 ? want[1] : want[0]), $sformatf("step %0d: the line comes back as %h", n, last_line));
      foreach (BESIDE[i]) begin
        at = LINE ^ BESIDE[i];
        places++;
        check(dram.read_line(at[25], at[24:23], at[22:7], {at[6:0], 3'd0}) === want[i],
              $sformatf("step %0d: the place %0d in the DRAM has %h", n, i, dram.read_line(at[25], at[24:23], at[22:7], {at[6:0], 3'd0})));
      end
    end
    foreach (BESIDE[i]) begin
      at = LINE ^ BESIDE[i];
      access(1'b0, at[25:23], at[22:7], at[6:0], '0, '0, 0);
      drain();
      check(last_line === want[i], $sformatf("the place %0d comes back as %h", i, last_line));
    end
  endtask

  // The two profiles of section 5.3 with a longer run for each delay
  task automatic profile();
    foreach (DELAYS[i]) begin
      reset(1);
      settings(FAST ? 17 : 11, FAST ? 3 : 0);
      check(mr[0] == (FAST ? 14'h0964 : 14'h0310) && mr[2] == (FAST ? 14'h0018 : 14'h0000) && t.trtw == (FAST ? 11 : 8), "the settings of section 5.3");
      phy.delay_min = DELAYS[i][0];
      phy.delay_max = DELAYS[i][1];
      start();
      check(dram.wr == t.twr && dram.tccd_l == t.tccd_l, "write recovery and distance in the mode registers");
      traffic(300);
      drain();
      compare_content();
    end
  endtask

  task automatic cover_points();
    if (PAIRS >= 90) begin
      for (int i = 9; i <= 24; i++) check(cl_seen[i] > 0, $sformatf("cover: no CL %0d", i));
      foreach (CWL_OF[i]) check(cwl_seen[CWL_OF[i]] > 0, $sformatf("cover: no CWL %0d", CWL_OF[i]));
      foreach (read_cross[p, m]) check(read_cross[p][m] > 0, $sformatf("cover: no READ in phase %0d with CL modulo 4 = %0d", p, m));
      foreach (write_cross[p, m]) check(write_cross[p][m] > 0, $sformatf("cover: no WRITE in phase %0d with CWL modulo 4 = %0d", p, m));
    end
    for (int p = 0; p < 4; p++) check(phase_seen[ACTIVATE][p] > 0 && phase_seen[READ][p] > 0 && phase_seen[WRITE][p] > 0 && phase_seen[PRECHARGE][p] > 0,
                                      $sformatf("cover: a command was never in phase %0d", p));
    for (int i = 1; i <= 16; i++) check(delay_seen[i] > 0, $sformatf("cover: no line after %0d cycles", i));
    check(in_a_row > 0, "cover: no lines in cycles that follow each other");
    check(group_seen[0] > 0 && group_seen[1] > 0, "cover: a bank group is missing");
    check(tight_reads > 0 && tight_writes > 0 && tight_turns > 0 && tight_returns > 0, "cover: no bursts at their smallest distance");
    check(shared_cycles > 0, "cover: no two commands in one cycle");
    check(resets_with_lines > 0 && resets_with_writes > 0 && short_resets > 0, "cover: no reset with lines or write data under way");
    check(unwritten > 0 && unwritten < returned / 2, "cover: no unwritten bytes, or hardly anything else");
    check(returned > 1000 && compared > 100, "cover: hardly any traffic");
    check(moved_early > 1000 && moved_unused > 1000 && moved_back > 1000, "cover: the outputs hardly move within a cycle");
    check(at_the_edge == 2, "cover: no command at the pins up to the edge that takes a reset");
    check(places == 32, "cover: no lines with bytes that were worked out by hand");
    $display("lines %0d, %0d with unwritten bytes, compared through the back door %0d, clocks at the pins %0d", returned, unwritten, compared, pin_checks);
  endtask

  // The mistakes -----------------------------------------------------------------------------------------

  localparam int ZERO_AND_17 [2] = '{0, 17};
  int reports_before = 0;

  task automatic part(input string name, input string labels);
    $display("PART %s: %s", name, labels);
  endtask

  // One edge with rst_n at 0 is enough for a reset, also when it is the first one of clk. The block is at work from the second
  // edge on, which shows the PHY the period, so this cycle already has everything: CK, the pins, and the watch for late changes
  task automatic first_cycles();
    part("the first edge of clk takes the reset, and the next cycle has a pulse in its second half", "PHY_LATE");
    @(posedge clk);
    #1ps rst_n = 1'b1;
    want_reset_n = 1'b1;
    @(posedge clk);
    #(period * 5 / 8 * 1ps) dfi.phy_cke = !dfi.phy_cke;
    #1ps dfi.phy_cke = !dfi.phy_cke;
    #((period - period * 5 / 8 - 2) * 1ps);
    check(clk_edges == 2 && ck_edges == 4, $sformatf("%0d periods of CK in the first cycle after the reset", ck_edges));
    check(pins.reset_n === 1'b1, "phy_reset_n of the first cycle after the reset does not reach the pin");
    @(posedge clk);
    #1ps check(phy.reports == 1, $sformatf("%0d reports for a pulse in the first cycle after the reset", phy.reports));
  endtask

  // Every line is written once and then read, all bytes each time. late_read and late_write move the latencies of the
  // controller against those of the mode registers. The answer is the number of lines that came back right and wrong
  task automatic with_latency(input int cl, input int code, input int late_read, input int late_write, output int stored);
    @(posedge clk);
    reset(2);
    settings(cl, code);
    t.cl += late_read;
    t.cwl += late_write;
    t.trtw = t.cl - t.cwl + 6;
    start();
    right = 0;
    wrong = 0;
    for (int i = 0; i < 24; i++) access(1'b1, 3'(i * 5), 16'd77, 7'(i), random_line(), '0, i % 5 == 4 ? 3 : 0);
    for (int i = 0; i < 24; i++) access(1'b0, 3'(i * 5), 16'd77, 7'(i), '0, '0, i % 5 == 4 ? 3 : 0);
    drain();
    stored = 0;
    foreach (content[key]) stored += int'(dram.read_line(key[25], key[24:23], key[22:7], {key[6:0], 3'd0}) === content[key]);
  endtask

  task automatic wrong_latencies();
    automatic int stored;
    for (int cl = 10; cl <= 23; cl++) begin
      automatic int code = cl % 7;                 // each CWL of the mode register but the last
      if (CWL_OF[code] > cl) code = 0;
      part($sformatf("CL %0d and CWL %0d", cl, CWL_OF[code]), "");
      with_latency(cl, code, 0, 0, stored);
      check(right == 24 && wrong == 0 && stored == 24, "the right latencies");
      part($sformatf("the controller has CL %0d, the DRAM %0d", cl + 1, cl), "PHY_STROBE");
      with_latency(cl, code, 1, 0, stored);
      check(right == 0 && wrong == 24 && stored == 24, $sformatf("CL one clock too long: %0d lines come back right, %0d are stored right", right, stored));
      part($sformatf("the controller has CL %0d, the DRAM %0d", cl - 1, cl), "PHY_STROBE");
      with_latency(cl, code, -1, 0, stored);
      check(right == 0 && wrong == 24 && stored == 24, $sformatf("CL one clock too short: %0d lines come back right, %0d are stored right", right, stored));
      part($sformatf("the controller has CWL %0d, the DRAM %0d", CWL_OF[code] + 1, CWL_OF[code]), "DRAM_DATA");
      with_latency(cl, code, 0, 1, stored);
      check(right == 0 && wrong == 24 && stored == 0, $sformatf("CWL one clock too long: %0d lines come back right, %0d are stored right", right, stored));
      part($sformatf("the controller has CWL %0d, the DRAM %0d", CWL_OF[code] - 1, CWL_OF[code]), "DRAM_DATA");
      with_latency(cl, code, 0, -1, stored);
      check(right == 0 && wrong == 24 && stored == 0, $sformatf("CWL one clock too short: %0d lines come back right, %0d are stored right", right, stored));
    end
  endtask

  // The other planted bugs of the plan that these models have to show
  task automatic wrong_controllers();
    automatic int stored;
    part("the mask of the last beat is ignored", "");
    @(posedge clk);
    reset(1);
    settings(11, 0);
    start();
    for (int i = 0; i < 8; i++) access(1'b1, 3'(i), 16'd5, 7'd9, random_line(), '0, 0);
    drop_mask = 1'b1;
    for (int i = 0; i < 8; i++) access(1'b1, 3'(i), 16'd5, 7'd9, random_line(), 16'h1000 << (i % 4), 0);
    drop_mask = 1'b0;
    right = 0;
    wrong = 0;
    for (int i = 0; i < 8; i++) access(1'b0, 3'(i), 16'd5, 7'd9, '0, '0, 0);
    drain();
    check(wrong == 8, $sformatf("without the mask %0d of 8 lines are wrong", wrong));
    for (int left_out = 0; left_out < 7; left_out++) begin
      part($sformatf("the start forgets MR%0d", ORDER[left_out]), "DRAM_MRS DRAM_START PHY_STROBE");
      @(posedge clk);
      reset(1);
      settings(11, 0);
      start(left_out);
      right = 0;
      wrong = 0;
      for (int i = 0; i < 4; i++) access(1'b1, 3'(i), 16'd5, 7'd9, random_line(), '0, 0);
      for (int i = 0; i < 4; i++) access(1'b0, 3'(i), 16'd5, 7'd9, '0, '0, 0);
      drain();
      check(wrong == 4, $sformatf("the DRAM answers without MR%0d", ORDER[left_out]));
    end
  endtask

  // The outputs of the block one after the other: 0 to 4 always mean something, 5 to 8 with a command, 9 and 10 with write data
  localparam string OUTPUT_NAMES [11] = '{"phy_cs_n", "phy_wrdata_en", "phy_rddata_en", "phy_reset_n", "phy_cke", "phy_act_n", "phy_bg", "phy_ba", "phy_a",
                                          "phy_wrdata", "phy_wrdata_mask"};
  localparam int BIT_5 = 11, BIT_10 = 12;          // two more bits of phy_a
  function automatic void flip(input int which, input int p);
    case (which)
      0: dfi.phy_cs_n[p]                = dfi.phy_cs_n[p] !== 1'b1;
      1: dfi.phy_wrdata_en[p]           = dfi.phy_wrdata_en[p] !== 1'b1;
      2: dfi.phy_rddata_en[p]           = dfi.phy_rddata_en[p] !== 1'b1;
      3: dfi.phy_reset_n                = dfi.phy_reset_n !== 1'b1;
      4: dfi.phy_cke                    = dfi.phy_cke !== 1'b1;
      5: dfi.phy_act_n[p]               = dfi.phy_act_n[p] !== 1'b1;
      6: dfi.phy_bg[p]                  = dfi.phy_bg[p] !== 1'b1;
      7: dfi.phy_ba[2 * p + 1]          = dfi.phy_ba[2 * p + 1] !== 1'b1;
      8: dfi.phy_a[17 * p + 16]         = dfi.phy_a[17 * p + 16] !== 1'b1;
      BIT_5: dfi.phy_a[17 * p + 5]      = dfi.phy_a[17 * p + 5] !== 1'b1;
      BIT_10: dfi.phy_a[17 * p + 10]    = dfi.phy_a[17 * p + 10] !== 1'b1;
      9: dfi.phy_wrdata[32 * p + 31]    = dfi.phy_wrdata[32 * p + 31] !== 1'b1;
      default: dfi.phy_wrdata_mask[4 * p + 3] = dfi.phy_wrdata_mask[4 * p + 3] !== 1'b1;
    endcase
  endfunction

  // A WRITE, and the slot in which an output means something for it, 1 ps after the beginning of its cycle. With used at 0 it is a
  // slot of the same cycle to which the signal means nothing
  task automatic write_until(input int which, input bit used, output int slot);
    access(1'b1, 3'($urandom), 16'd5, 7'd9, random_line(), '0, 0);
    slot = last_move + (which >= 9 ? t.cwl : 0);
    if (!used || which < 5) slot = last_move / 4 * 4 + (last_move + 2) % 4;          // no command and no data in this slot
    while (cycle < slot / 4) begin @(posedge clk); #1ps; end
  endtask

  // A pulse on one output between two parts of its cycle in percent. At 100 the next cycle takes it back
  task automatic pulse(input int which, input int slot, input int from, input int till);
    pulse_ps(which, slot, period * from / 100, period * till / 100);
  endtask

  // The same with times in ps
  task automatic pulse_ps(input int which, input int slot, input int from, input int till);
    #((from - 1) * 1ps) flip(which, slot % 4);
    if (till < period) #((till - from) * 1ps) flip(which, slot % 4);
    @(posedge clk);
    #1ps;
  endtask

  localparam int LATE [5][2] = '{'{51, 52}, '{65, 75}, '{95, 98}, '{97, 100}, '{60, 100}};       // two of them after 15/16 of the cycle
  task automatic late_pulses();
    automatic int earlier, slot;
    foreach (OUTPUT_NAMES[which]) begin
      part($sformatf("%s has a pulse in the second half of a cycle", OUTPUT_NAMES[which]), "PHY_LATE");
      foreach (LATE[i]) begin
        earlier = phy.reports;
        write_until(which, 1'b1, slot);
        pulse(which, slot, LATE[i][0], LATE[i][1]);
        check(phy.reports == earlier + 1, $sformatf("%0d reports for a pulse on %s from %0d to %0d percent",
                                                    phy.reports - earlier, OUTPUT_NAMES[which], LATE[i][0], LATE[i][1]));
      end
    end
    part("pulses that the specification allows", "");
    earlier = phy.reports;
    foreach (OUTPUT_NAMES[which]) begin
      write_until(which, 1'b1, slot);
      pulse(which, slot, 5, 15);
      write_until(which, 1'b1, slot);
      pulse(which, slot, 20, 49);
      check(phy.reports == earlier, $sformatf("a report for a pulse on %s in the first half", OUTPUT_NAMES[which]));
      if (which >= 5) for (int i = 0; i <= 5; i++) begin
        write_until(which, 1'b0, slot);
        if (i < 5) pulse(which, slot, LATE[i][0], LATE[i][1]);
        else pulse(which, slot, 50, 100);
      end
      check(phy.reports == earlier, $sformatf("a report for a pulse on %s in a slot to which it means nothing", OUTPUT_NAMES[which]));
    end
    refresh();                                     // the next parts begin with closed banks
    drain();
  endtask

  // With a command, too, some bits mean nothing. The bits are those of the table of section 2.4, by hand: 1 for the signals 5 to
  // 8, then the bits 5 and 10 of phy_a, where the table specifies the value
  localparam command_e OPEN_COMMANDS [4] = '{PRECHARGE, PRECHARGE_ALL, REFRESH, ZQCL};
  localparam bit [16:0] OPEN_CODES [4] = '{17'h08000, 17'h08400, 17'h04000, 17'h18400};
  localparam int       OPEN_BITS [6] = '{5, 6, 7, 8, BIT_5, BIT_10};
  localparam bit       SPECIFIED [4][6] = '{'{1, 1, 1, 1, 0, 1}, '{1, 0, 0, 1, 0, 1}, '{1, 0, 0, 1, 0, 0}, '{1, 0, 0, 1, 0, 1}};
  task automatic open_bits();
    automatic int earlier, slot;
    for (int used = 0; used < 2; used++) begin
      part(used == 1 ? "a bit that the command specifies changes late" : "a bit that the command leaves open changes late", used == 1 ? "PHY_LATE" : "");
      foreach (OPEN_COMMANDS[c]) foreach (OPEN_BITS[b]) if (SPECIFIED[c][b] == 1'(used)) for (int i = 1; i < 5; i += 3) begin
        place(OPEN_COMMANDS[c], cursor, 1'b1, 3'($urandom), OPEN_CODES[c], slot);
        cursor = slot + 16;                        // the models check no limit of time
        while (cycle < slot / 4) begin @(posedge clk); #1ps; end
        earlier = phy.reports;
        pulse(OPEN_BITS[b], slot, LATE[i][0], LATE[i][1]);
        check(phy.reports == earlier + used, $sformatf("%0d reports for a pulse on the signal %0d of %s",
                                                       phy.reports - earlier, OPEN_BITS[b], OPEN_COMMANDS[c].name()));
      end
    end
  endtask

  // A bit that the command leaves open may change between 0 and 1, but it has to be one of them from the middle on (section 2.4)
  function automatic void set_open(input int which, input int p, input logic value);
    case (which)
      6: dfi.phy_bg[p] = value;
      7: dfi.phy_ba[2 * p + 1] = value;
      BIT_5: dfi.phy_a[17 * p + 5] = value;
      default: dfi.phy_a[17 * p + 10] = value;
    endcase
  endfunction

  task automatic unknown_bits();
    automatic int earlier, slot, tried = 0;
    part("a bit that the command leaves open becomes unknown late", "PHY_LATE");
    foreach (OPEN_COMMANDS[c]) foreach (OPEN_BITS[b]) if (!SPECIFIED[c][b]) for (int i = 0; i < 4; i++) begin
      place(OPEN_COMMANDS[c], cursor, 1'b1, 3'd0, OPEN_CODES[c], slot);
      cursor = slot + 16;
      while (cycle < slot / 4) begin @(posedge clk); #1ps; end
      earlier = phy.reports;
      #(period * 0.65 * 1ps) set_open(OPEN_BITS[b], slot % 4, i[0] ? 1'bz : 1'bx);
      if (i[1]) #(period * 0.1 * 1ps) set_open(OPEN_BITS[b], slot % 4, 1'b0);
      @(posedge clk);
      #1ps;
      tried++;
      check(phy.reports == earlier + 1, $sformatf("%0d reports for an unknown bit in the signal %0d of %s",
                                                  phy.reports - earlier, OPEN_BITS[b], OPEN_COMMANDS[c].name()));
    end
    check(tried == 44, "cover: the open bits of the commands");         // 11 bits, four times each
    part("a bit that the command leaves open is unknown in the middle", "DRAM_PIN");
    foreach (OPEN_COMMANDS[c]) begin
      place(OPEN_COMMANDS[c], cursor, 1'b1, 3'd0, OPEN_CODES[c], slot);
      tape[slot % SIZE].a[5] = 1'bx;
      cursor = slot + 16;
      earlier = dram.reports;
      while (cycle < slot / 4 + 3) begin @(posedge clk); #1ps; end
      check(dram.reports == earlier + 1, $sformatf("%0d reports of the DRAM for an unknown bit of %s", dram.reports - earlier, OPEN_COMMANDS[c].name()));
    end
  endtask

  // Every single bit in every phase, since a fault may be in one of them alone. In a slot the bits have these numbers: 0 to 16
  // phy_a, 17 and 18 phy_ba, 19 phy_bg, 20 phy_act_n, 21 to 52 phy_wrdata, 53 to 56 phy_wrdata_mask, 57 phy_cs_n, 58
  // phy_wrdata_en, 59 phy_rddata_en, 60 phy_reset_n and 61 phy_cke
  localparam int SLOT_BITS = 62;
  function automatic logic get_bit(input int p, input int b);
    case (b) inside
      [0:16]:  return dfi.phy_a[17 * p + b];
      17, 18:  return dfi.phy_ba[2 * p + b - 17];
      19:      return dfi.phy_bg[p];
      20:      return dfi.phy_act_n[p];
      [21:52]: return dfi.phy_wrdata[32 * p + b - 21];
      [53:56]: return dfi.phy_wrdata_mask[4 * p + b - 53];
      57:      return dfi.phy_cs_n[p];
      58:      return dfi.phy_wrdata_en[p];
      59:      return dfi.phy_rddata_en[p];
      60:      return dfi.phy_reset_n;
      default: return dfi.phy_cke;
    endcase
  endfunction

  function automatic void set_bit(input int p, input int b, input logic value);
    case (b) inside
      [0:16]:  dfi.phy_a[17 * p + b] = value;
      17, 18:  dfi.phy_ba[2 * p + b - 17] = value;
      19:      dfi.phy_bg[p] = value;
      20:      dfi.phy_act_n[p] = value;
      [21:52]: dfi.phy_wrdata[32 * p + b - 21] = value;
      [53:56]: dfi.phy_wrdata_mask[4 * p + b - 53] = value;
      57:      dfi.phy_cs_n[p] = value;
      58:      dfi.phy_wrdata_en[p] = value;
      59:      dfi.phy_rddata_en[p] = value;
      60:      dfi.phy_reset_n = value;
      default: dfi.phy_cke = value;
    endcase
  endfunction

  // The commands, and 1 for each of the bits 20 to 0 that the table of section 2.4 specifies for them. The others are open: 13
  // for PRECHARGE of one bank, 16 of all banks, 17 for REFRESH and 16 for ZQCL
  localparam command_e  SWEPT [8] = '{ACTIVATE, READ, WRITE, MRS, PRECHARGE, PRECHARGE_ALL, REFRESH, ZQCL};
  localparam bit [20:0] TABLE [8] = '{21'h1FFFFF, 21'h1FFFFF, 21'h1FFFFF, 21'h1FFFFF, 21'h1FC400, 21'h11C400, 21'h11C000, 21'h11C400};
  int swept = 0, swept_open = 0, swept_late = 0;

  // The bit changes to the other known value, to X or to Z for 1 ps at 65% of the cycle, 1 ps after whose beginning this is called
  task automatic sweep_bit(input string where, input int p, input int b, input int kind, input bit late);
    automatic int earlier = phy.reports, earlier_dram = dram.reports;
    automatic logic was;
    #((period * 65 / 100 - 1) * 1ps);
    was = get_bit(p, b);
    set_bit(p, b, kind == 0 ? was !== 1'b1 : kind == 1 ? 1'bx : 1'bz);
    #1ps set_bit(p, b, was);
    @(posedge clk);
    #1ps;
    swept++;
    swept_late += int'(late);
    check(phy.reports == earlier + int'(late) && dram.reports == earlier_dram,
          $sformatf("%0d reports for the bit %0d of %s in phase %0d, change %0d", phy.reports - earlier, b, where, p, kind));
  endtask

  // One command in the wanted phase, with random values in its open bits, and what it needs around it
  task automatic swept_command(input int c, input int p, output int slot);
    automatic bit [2:0] bank = 3'($urandom);
    automatic int number = $urandom_range(6);
    automatic bit [20:0] code;
    cursor = most(cursor, 4 * (cycle + 2));
    cursor = (cursor + 3) / 4 * 4 + p;
    case (SWEPT[c])
      READ, WRITE: begin                           // the row is open, and the distances in the bank are over
        access(SWEPT[c] == WRITE, 3'd2, 16'd5, 7'd9, random_line(), '0, 0);
        slot = last_move;
        cursor = slot + 8;                         // the models check no limit of time
      end
      default: begin
        case (SWEPT[c])
          ACTIVATE: code = {1'b0, bank, 1'b0, 16'($urandom)};
          MRS:      code = {1'b1, 3'(number), 3'd0, mr[number]};
          default:  code = {4'b1000, OPEN_CODES[c - 4]} | (21'($urandom) & ~TABLE[c]) | (SWEPT[c] == PRECHARGE ? {1'b0, bank, 17'd0} : '0);
        endcase
        place(SWEPT[c], cursor, code[20], code[19:17], code[16:0], slot);
        cursor = slot + 4;
        if (SWEPT[c] == ACTIVATE) begin            // the bank is closed for the next one
          place(PRECHARGE, cursor, 1'b1, bank, 17'h08000, number);
          cursor = number + 1;
        end
      end
    endcase
    check(slot % 4 == p, "the phase of a command in the sweep");
    while (cycle < slot / 4) begin @(posedge clk); #1ps; end
  endtask

  // The row of the sweep is open after this, and no distance to a command before holds back the next one
  task automatic room_for_access();
    access(1'b1, 3'd2, 16'd5, 7'd9, random_line(), '0, 0);
    cursor = last_move + 40;
  endtask

  task automatic every_bit();
    automatic int slot;
    for (int known = 1; known >= 0; known--) begin
      part(known == 1 ? "single bits that the command leaves open change to a known value" : "single bits that the command leaves open become unknown",
           known == 1 ? "" : "PHY_LATE");
      for (int c = 4; c < 8; c++) for (int p = 0; p < 4; p++) for (int b = 0; b < 21; b++) if (!TABLE[c][b])
        for (int kind = known == 1 ? 0 : 1; kind < (known == 1 ? 1 : 3); kind++) begin
          swept_command(c, p, slot);
          sweep_bit(SWEPT[c].name(), p, b, kind, known == 0);
          swept_open++;
        end
    end
    check(swept_open == 744 && swept_late == 496, "cover: the open bits of the commands, one by one");
    part("single bits that the command specifies change", "PHY_LATE");
    for (int c = 0; c < 8; c++) begin
      if (SWEPT[c] == READ) room_for_access();
      if (SWEPT[c] == MRS) begin
        drain();
        refresh();
        drain();
      end
      for (int p = 0; p < 4; p++) for (int b = 0; b < 21; b++) if (TABLE[c][b]) for (int kind = 0; kind < 3; kind++) begin
        swept_command(c, p, slot);
        sweep_bit(SWEPT[c].name(), p, b, kind, 1'b1);
      end
    end
    part("single bits of write data, of its mask and of the control signals change", "PHY_LATE");
    room_for_access();
    for (int p = 0; p < 4; p++) for (int b = 21; b < SLOT_BITS; b++) for (int kind = 0; kind < 3; kind++) begin
      swept_command(2, (p - t.cwl) & 3, slot);
      slot += t.cwl;                               // the first slot of the data
      while (cycle < slot / 4) begin @(posedge clk); #1ps; end
      check(slot % 4 == p && dfi.phy_wrdata_en[p] === 1'b1, "the phase of the write data in the sweep");
      sweep_bit("a slot with write data", p, b, kind, 1'b1);
    end
    refresh();
    drain();
    part("single bits without a meaning change", "");
    for (int p = 0; p < 4; p++) for (int b = 0; b < 57; b++) for (int kind = 0; kind < 3; kind++) begin
      check(dfi.phy_cs_n === 4'b1111 && dfi.phy_wrdata_en === 4'b0000, "the cycle has no command and no write data");
      sweep_bit("an empty slot", p, b, kind, 1'b0);
    end
    // Open bits, bits of the table, data with the mask and the controls, empty slots
    check(swept == 744 + 12 * (4 * 21 + 8 + 5 + 4 + 5) + 12 * 41 + 12 * 57, $sformatf("cover: %0d changes of single bits", swept));
  endtask

  // The shortest change that the time of the simulation can show is no change without a width
  task automatic one_ps();
    automatic int earlier, slot;
    automatic int from [4] = '{middle() - 2, middle() + 1, period * 54 / 100, period - 2};
    foreach (from[i]) begin
      part($sformatf("pulses of 1 ps, %0d ps after the edge", from[i]), i == 0 ? "" : "PHY_LATE");
      foreach (OUTPUT_NAMES[which]) begin
        write_until(which, 1'b1, slot);
        earlier = phy.reports;
        pulse_ps(which, slot, from[i], from[i] + 1);
        check(phy.reports == earlier + int'(i != 0), $sformatf("%0d reports for 1 ps on %s, %0d ps after the edge",
                                                               phy.reports - earlier, OUTPUT_NAMES[which], from[i]));
      end
    end
  endtask

  // Exactly in the middle a change is late, whether it comes before the PHY has read the interface in this moment or after it. The
  // PHY plans its reading at 7/16 of the cycle, so what is planned earlier comes first. It has to send what stood there before
  int orders [2];
  task automatic to_the_middle(input bit first);
    if (first) #((middle() - 1) * 1ps);
    else begin
      #((middle() - 2) * 1ps);
      #1ps;
    end
    orders[phy.watching]++;
  endtask

  task automatic in_the_middle();
    automatic int earlier, slot;
    orders = '{0, 0};
    foreach (OUTPUT_NAMES[which]) begin
      part($sformatf("%s changes in the middle of a cycle", OUTPUT_NAMES[which]), "PHY_LATE");
      for (int first = 0; first < 2; first++) begin
        write_until(which, 1'b1, slot);
        earlier = phy.reports;
        to_the_middle(1'(first));
        flip(which, slot % 4);
        @(posedge clk);
        #1ps;
        check(phy.reports == earlier + 1, $sformatf("%0d reports for a change of %s in the middle, %s the PHY reads",
                                                    phy.reports - earlier, OUTPUT_NAMES[which], first == 1 ? "before" : "after"));
      end
    end
    check(orders[0] >= 11 && orders[1] >= 11, $sformatf("cover: %0d changes came before the reading of the PHY and %0d after it", orders[0], orders[1]));
    part("outputs that get their value in the last ps before the middle", "");
    foreach (OUTPUT_NAMES[which]) for (int i = 0; i < 4; i++) begin
      write_until(which, 1'b1, slot);
      earlier = phy.reports;
      pulse_ps(which, slot, period * 20 / 100, middle() - 1);
      check(phy.reports == earlier, $sformatf("%0d reports for a value of %s that comes 1 ps before the middle", phy.reports - earlier, OUTPUT_NAMES[which]));
    end
  endtask

  // A change that is undone in the same moment has no width. It is undone at once, or after some rounds of nonblocking assignments
  localparam int MOMENTS [5] = '{25, 50, 50, 75, 97};           // the middle in both orders
  task automatic without_width();
    automatic int earlier, slot;
    part("changes that are undone in the same moment", "");
    earlier = phy.reports;
    foreach (OUTPUT_NAMES[which]) begin
      foreach (MOMENTS[m]) for (int rounds = 0; rounds < 4; rounds++) begin
        write_until(which, 1'b1, slot);
        if (MOMENTS[m] == 50) to_the_middle(m == 1);
        else #((period * MOMENTS[m] / 100 - 1) * 1ps);
        flip(which, slot % 4);
        #0;
        repeat (rounds) begin
          turn <= !turn;
          @(turn);
        end
        flip(which, slot % 4);
        @(posedge clk);
        #1ps;
      end
      check(phy.reports == earlier, $sformatf("%0d reports for pulses without a width on %s", phy.reports - earlier, OUTPUT_NAMES[which]));
      earlier = phy.reports;
    end
    refresh();
    drain();
  endtask

  task automatic wrong_interface();
    @(posedge clk);
    reset(1);
    settings(11, 0);
    part("the block changes a command late", "PHY_LATE");
    start();
    @(posedge clk);
    #(period * 0.7 * 1ps) dfi.phy_cs_n = 4'b1011;
    repeat (4) @(posedge clk);
    check(phy.reports == reports_before + 1, "one report for the late command");
    part("an unspecified signal changes late", "");
    @(posedge clk);
    #(period * 0.7 * 1ps) dfi.phy_a = '0;
    dfi.phy_wrdata = '0;
    repeat (4) @(posedge clk);
    late_pulses();
    open_bits();
    unknown_bits();
    every_bit();
    one_ps();
    in_the_middle();
    without_width();
    part("an enable is unknown", "PHY_PIN");
    @(posedge clk);
    #(period * 0.2 * 1ps) dfi.phy_wrdata_en = 4'b0x00;
    repeat (4) @(posedge clk);
    part("read slots that make no line", "PHY_SLOTS");
    #1ps;
    for (int i = 0; i < 3; i++) tape[(4 * cycle + 40 + i) % SIZE].rd = 1'b1;
    repeat (20) @(posedge clk);
    foreach (ZERO_AND_17[i]) begin
      part($sformatf("a delay of %0d cycles", ZERO_AND_17[i]), "PHY_SETTING");
      phy.delay_min = 2;
      phy.delay_max = 2;
      if (i == 0) phy.delay_min = ZERO_AND_17[i];
      else phy.delay_max = ZERO_AND_17[i];
      forget();
      access(1'b1, 3'd1, 16'd5, 7'd9, random_line(), '0, 0);
      access(1'b0, 3'd1, 16'd5, 7'd9, '0, '0, 0);
      while (waits.size() > 0) @(posedge clk);
      refresh();
    end
    phy.delay_min = 2;
    part("the period of clk changes", "PHY_CLOCK");
    period = period + 100;
    repeat (2) @(posedge clk);
  endtask

  initial begin
    foreach (tape[i]) tape[i] = DES;
    if (FAULTS) first_cycles();
    else begin
      repeat (3) @(posedge clk);                   // the outputs of the block are X, and the DRAM must not see them
      check(phy.reports == 0 && dram.reports == 0 && pins.reset_n === 1'b0 && pins.cs_n === 1'b1, "the pins before the first reset");
    end
    reset(1);
    if (FAULTS) begin
      trusting = 1'b0;
      wrong_latencies();
      wrong_controllers();
      reports_before = phy.reports;
      wrong_interface();
    end else begin
      all_pairs();
      @(posedge clk);
      reset(1);
      random_resets();
      reset_at_edge();
      physical_lines();
      @(posedge clk);
      profile();
      check(phy.reports == 0 && dram.reports == 0, "a report without a mistake");
      cover_points();
    end
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
