// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The monitors dfi_mon and pin_mon by themselves. The bench drives random slots at the PHY interface and other random slots
// at the pins, keeps what it drove, and compares each slot that the monitors give: the number, the command, the bank, the
// row, the column, the value of a mode register, and the signals beside the command. A module and a class read each stream.
module tb;
  timeunit 1ns; timeprecision 1ps;
  import ddr_pkg::*;
  import ddr_rules_pkg::*;

  int checks = 0;
  logic clk = 1'b0;
  bit   clk_stands = 1'b0;
  int   period_ps = 5000, high_ps = 2500;  // of the cycle that runs
  bit   times_only = 1'b0;  // the last part looks at no slot
  logic rst_n = 1'b1;
  dfi_if     dfi (.clk, .rst_n);
  ddr4_if    pins ();
  ddr_cmd_if phy_cmds (), pin_cmds ();
  dfi_mon u_dfi_mon (.dfi(dfi), .out(phy_cmds));
  pin_mon u_pin_mon (.pins(pins), .out(pin_cmds));

  slot_t phy_want[$], pin_want[$];

  function automatic void same(string what, logic [63:0] got, logic [63:0] wanted);
    checks++;
    if (got !== wanted) $error("WRONG %s: 0x%h, wanted 0x%h", what, got, wanted);
  endfunction

  // A random slot, coded with the table of section 2.4: ACT_n, BG, BA, A. The fields that the command has are in s
  function automatic logic [20:0] random_slot(output slot_t s);
    automatic int          kind = $urandom_range(13);
    automatic logic [2:0]  bank = 3'($urandom);
    automatic logic [16:0] any = 17'($urandom);
    s = '0;
    s.known = 1'b1; s.act_n = 1'b1; s.bank = bank; s.cmd = NONE;
    case (kind)
      0, 1: begin s.act_n = 1'b0; s.cmd = ACTIVATE; s.row = any[15:0]; s.a = {1'b0, any[15:0]}; end
      2:    begin s.cmd = READ; s.col = {any[9:3], 3'd0}; s.a = {3'd5, 4'b0100, s.col}; end
      3:    begin s.cmd = WRITE; s.col = {any[9:3], 3'd0}; s.a = {3'd4, 4'b0100, s.col}; end
      4:    begin s.cmd = PRECHARGE; s.a = {3'd2, any[13:11], 1'b0, any[9:0]}; end
      5:    begin s.cmd = PRECHARGE_ALL; s.a = {3'd2, any[13:11], 1'b1, any[9:0]}; end
      6:    begin s.cmd = REFRESH; s.a = {3'd1, any[13:0]}; end
      7:    begin s.cmd = MRS; s.mode = any[13:0]; s.a = {3'd0, any[13:0]}; end
      8:    begin s.cmd = ZQCL; s.a = {3'd6, any[13:11], 1'b1, any[9:0]}; end
      9:    begin s.a = {3'd6, any[13:11], 1'b0, any[9:0]}; end   // the short calibration is no command of the table
      10:   begin s.a = {3'd7, any[13:0]}; end
      11:   begin s.cmd = REFRESH; s.a = {3'd1, any[13:0]}; s.a[$urandom_range(13)] = 1'bx; s.known = 1'b0; end
      default: begin s.cs_n = 1'b1; s.cmd = DES; end
    endcase
    if (kind > 11) return $urandom_range(1) ? 21'($urandom) : 'x;
    return {s.act_n, s.bank, s.a};
  endfunction

  // The rows that are open, as the bench sees them. READ and WRITE get theirs
  int checks_of_rows = 0;
  typedef logic [15:0] rows_t[8];

  function automatic void open_row(ref rows_t rows, ref slot_t s);
    if (s.cmd inside {READ, WRITE}) s.row = s.reset_n === 1'b0 ? 'x : rows[s.bank];
    if (s.cmd == ACTIVATE) rows[s.bank] = s.row;
    for (int b = 0; b < 8; b++) if (s.reset_n === 1'b0 || s.cmd == PRECHARGE_ALL || (s.cmd == PRECHARGE && b == int'(s.bank))) rows[b] = 'x;
  endfunction

  function automatic void compare(string place, slot_t got, slot_t w);
    automatic string at = $sformatf("%s slot %0d ", place, w.slot);
    same({at, "number"}, got.slot, w.slot);
    same({at, "cs_n"}, 64'(got.cs_n), 64'(w.cs_n));
    same({at, "command"}, 64'(got.cmd), 64'(w.cmd));
    same({at, "pins"}, 64'({got.reset_n, got.cke}), 64'({w.reset_n, w.cke}));
    same({at, "data slots"}, 64'({got.wrdata_en, got.rddata_en, got.line, got.odt}), 64'({w.wrdata_en, w.rddata_en, w.line, w.odt}));
    same({at, "moved"}, 64'(got.moved), 64'(w.moved));
    if (w.wrdata_en) same({at, "mask"}, 64'(got.mask), 64'(w.mask));
    if (w.cs_n !== 1'b0) return;
    same({at, "known"}, 64'(got.known), 64'(w.known));
    same({at, "code"}, 64'({got.act_n, got.bank, got.a}), 64'({w.act_n, w.bank, w.a}));
    if (w.cmd == ACTIVATE) same({at, "row"}, 64'(got.row), 64'(w.row));
    if (w.cmd inside {READ, WRITE}) begin
      same({at, "column"}, 64'(got.col), 64'(w.col)); same({at, "open row"}, 64'(got.row), 64'(w.row)); checks_of_rows += int'(!$isunknown(w.row));
    end
    if (w.cmd == MRS) same({at, "mode register"}, 64'(got.mode), 64'(w.mode));
  endfunction

  // Readers: a module takes every slot, a class the commands alone -----------------------------------------------------

  int unsigned phy_seen = 0, pin_seen = 0;
  always begin
    automatic slot_t s;
    phy_cmds.next_slot(phy_seen, s);
    same($sformatf("phy slot %0d time", s.slot), s.at_ps, 64'(watch.now()));
    if (phy_want.size() == 0) $error("WRONG phy: slot %0d is one too many", s.slot); else compare("phy", s, phy_want.pop_front());
  end
  always begin
    automatic slot_t s;
    pin_cmds.next_slot(pin_seen, s);
    same($sformatf("pins slot %0d time", s.slot), s.at_ps, 64'(watch.now() - 1));  // the monitor gives it 1 ps after its edge
    if (times_only) begin end
    else if (pin_want.size() == 0) $error("WRONG pins: slot %0d is one too many", s.slot); else compare("pins", s, pin_want.pop_front());
  end

  class reader;
    virtual ddr_cmd_if cmds;
    slot_t       got[$];
    int unsigned seen = 0;
    task run();
      slot_t s;
      forever begin cmds.next_command(seen, s); got.push_back(s); end
    endtask
  endclass
  reader phy_reader = new, pin_reader = new;
  slot_t phy_commands[$], pin_commands[$];

  function automatic void compare_commands(string place, reader r, ref slot_t want[$]);
    same({place, " number of commands"}, 64'(r.got.size()), 64'(want.size()));
    for (int k = 0; k < r.got.size() && k < want.size(); k++) begin
      same($sformatf("%s command %0d slot", place, k), r.got[k].slot, want[k].slot);
      same($sformatf("%s command %0d", place, k), 64'(r.got[k].cmd), 64'(want[k].cmd));
    end
  endfunction

  // The PHY interface: one cycle after the other, with <= after the rising edge ------------------------------------------

  logic glitch_bit = 1'b0;                         // X or Z: the value of the pulse. 0: the other one

  function automatic logic other(logic b);  // also for an X
    return glitch_bit === 1'b0 || $isunknown(b) ? b === 1'b0 : glitch_bit;
  endfunction

  // A bit that changes for a while. field: 0 to 4 are signals that always count, 5 to 8 the code, 9 and 10 the data. RDDATA_VALID,
  // 11, is no output of the block. k: the bit of the field. The times are ps from now on. Without a width the bit goes back in the
  // same moment, behind everything that has seen the change
  function automatic int bit_of(int field, int p);
    case (field)
      7:       return 2 * p + $urandom_range(1);
      8:       return 17 * p + $urandom_range(16);
      9:       return 32 * p + $urandom_range(31);
      10:      return 4 * p + $urandom_range(3);
      default: return p;
    endcase
  endfunction

  // Whether section 2.4 gives a meaning to a bit of the code. The bits of a command that its table leaves open have none
  function automatic bit has_meaning(slot_t s, int field, int a_bit);
    if (s.cs_n !== 1'b0) return 1'b0;
    if (field inside {6, 7}) return !(s.cmd inside {PRECHARGE_ALL, REFRESH, ZQCL});
    if (field == 8 && s.cmd == REFRESH) return a_bit > 13;
    if (field == 8 && s.cmd inside {PRECHARGE, PRECHARGE_ALL, ZQCL}) return a_bit > 13 || a_bit == 10;
    return 1'b1;
  endfunction

  task automatic pulse(int field, int k, int from, int upto, logic glitch);  // glitch: X or Z, or 0 for the other value
    automatic logic was;
    #(from * 1ps);
    glitch_bit = glitch;
    case (field)
      0: begin was = dfi.phy_reset_n; dfi.phy_reset_n = other(was); end           1: begin was = dfi.phy_cke; dfi.phy_cke = other(was); end
      2: begin was = dfi.phy_cs_n[k]; dfi.phy_cs_n[k] = other(was); end           3: begin was = dfi.phy_wrdata_en[k]; dfi.phy_wrdata_en[k] = other(was); end
      4: begin was = dfi.phy_rddata_en[k]; dfi.phy_rddata_en[k] = other(was); end 5: begin was = dfi.phy_act_n[k]; dfi.phy_act_n[k] = other(was); end
      6: begin was = dfi.phy_bg[k]; dfi.phy_bg[k] = other(was); end               7: begin was = dfi.phy_ba[k]; dfi.phy_ba[k] = other(was); end
      8: begin was = dfi.phy_a[k]; dfi.phy_a[k] = other(was); end                 9: begin was = dfi.phy_wrdata[k]; dfi.phy_wrdata[k] = other(was); end
      10: begin was = dfi.phy_wrdata_mask[k]; dfi.phy_wrdata_mask[k] = other(was); end
      default: begin was = dfi.phy_rddata_valid; dfi.phy_rddata_valid = other(was); end
    endcase
    if (upto > from) #((upto - from) * 1ps); else #0;
    case (field)
      0: dfi.phy_reset_n <= was;    1: dfi.phy_cke <= was;     2: dfi.phy_cs_n[k] <= was;   3: dfi.phy_wrdata_en[k] <= was;  4: dfi.phy_rddata_en[k] <= was;
      5: dfi.phy_act_n[k] <= was;   6: dfi.phy_bg[k] <= was;   7: dfi.phy_ba[k] <= was;     8: dfi.phy_a[k] <= was;          9: dfi.phy_wrdata[k] <= was;
      10: dfi.phy_wrdata_mask[k] <= was;                       default: dfi.phy_rddata_valid <= was;
    endcase
  endtask

  int pulses[12][2];  // for each field: how often nothing had to be said, and how often something
  int shapes[6][2];   // the same for each shape of a pulse
  int vague = 0;      // commands with an X or Z in the second half that is gone at its end

  task automatic phy_side(int cycles);
    automatic longint cycle = 0;
    automatic rows_t  rows = '{default: 'x};
    {dfi.phy_cs_n, dfi.phy_reset_n} = 'x;           // nothing is specified before the first reset, and nothing may come out
    repeat (5) begin @(posedge clk); cycle++; dfi.phy_cs_n <= 4'($urandom); dfi.phy_a <= 68'($urandom); end
    rst_n <= 1'b0; @(posedge clk); cycle++;
    for (int c = 0; c < cycles; c++) begin
      automatic logic [3:0]  cs_n, act_n, bg, wr, rd;
      automatic logic [7:0]  ba;
      automatic logic [67:0] a;
      automatic logic [15:0] mask;
      automatic logic        reset_n, cke, line;
      automatic int          field = $urandom_range(23), at = $urandom_range(3), k = bit_of(field, at);  // a pulse in half of the cycles
      // The last ps of the first half, and a pulse: 0 and 1 from the middle or later on, 2 from the first half into the second one, 3 up to
      // the exact middle, 4 in the first half, 5 without a width. The value just before the middle is the one that has to stay
      automatic int          first_half = (period_ps - 1) / 2, shape = $urandom_range(5), from, upto;
      automatic bit          late = 1'($urandom), counts;
      automatic logic        glitch = $urandom_range(2) > 0 ? 1'b0 : $urandom_range(1) ? 1'bx : 1'bz;
      automatic bit          told = 1'b0;
      // The first cycle is the one that begins with the edge in reset. rst_n may be 0 again later
      if (late && shape inside {2, 3, 4}) shape = 0;  // the outputs settle at the end of the first half
      case (shape)
        0: begin from = first_half + 1; upto = $urandom_range(period_ps - 1, from + 1); end
        1: begin from = $urandom_range(period_ps - 2, first_half + 1); upto = c % 7 == 0 ? period_ps - 1 : $urandom_range(period_ps - 1, from + 1); end
        2: begin from = $urandom_range(first_half, 1); upto = $urandom_range(period_ps - 1, first_half + 1); end
        3: begin from = $urandom_range(first_half, 1); upto = first_half + 1; end
        4: begin from = $urandom_range(first_half - 1, 1); upto = c % 7 == 0 ? first_half : $urandom_range(first_half, from + 1); end
        default: begin from = $urandom_range(period_ps - 1, first_half + 1); upto = from; end
      endcase
      counts = shape < 4;
      reset_n = c > 0 && $urandom_range(9) > 0; cke = $urandom_range(9) > 0; line = 1'($urandom); wr = 4'($urandom); rd = 4'($urandom); mask = 16'($urandom);
      for (int p = 0; p < 4; p++) begin
        automatic slot_t s;
        automatic logic [20:0] code = random_slot(s);
        cs_n[p] = s.cs_n; {act_n[p], bg[p], ba[2*p +: 2], a[17*p +: 17]} = code;
        s.slot = 64'(4 * cycle + p); s.reset_n = reset_n; s.cke = cke; s.wrdata_en = wr[p]; s.rddata_en = rd[p]; s.mask = mask[4*p +: 4];
        s.line = p == 0 && line;
        s.moved[MOVED_SIGNAL] = counts && ((p == at && field inside {2, 3, 4}) || (p == 0 && field inside {0, 1}));
        s.moved[MOVED_CODE] = counts && p == at && field inside {5, 6, 7, 8} && has_meaning(s, field, k - 17 * p);
        s.moved[MOVED_DATA] = counts && p == at && field inside {9, 10} && wr[p];
        if (counts && p == at && field inside {5, 6, 7, 8} && s.cs_n === 1'b0 && $isunknown(glitch)) begin s.known = 1'b0; vague++; end
        told |= s.moved != '0;
        open_row(rows, s);
        phy_want.push_back(s);
        if (s.cs_n === 1'b0) phy_commands.push_back(s);
      end
      // The outputs of the block may settle until just before the middle of the cycle (2.4)
      if (late) begin
        dfi.phy_cs_n <= 4'($urandom); dfi.phy_act_n <= 'x; dfi.phy_bg <= 4'($urandom); dfi.phy_a <= 'x; dfi.phy_wrdata_en <= 4'($urandom);
        dfi.phy_reset_n <= ~reset_n; dfi.phy_cke <= ~cke; dfi.phy_rddata_en <= 'x;
        #(first_half * 1ps);
        from -= first_half; upto -= first_half;
      end
      dfi.phy_cs_n <= cs_n; dfi.phy_act_n <= act_n; dfi.phy_bg <= bg; dfi.phy_ba <= ba; dfi.phy_a <= a;
      dfi.phy_wrdata_en <= wr; dfi.phy_rddata_en <= rd; dfi.phy_wrdata_mask <= mask; dfi.phy_rddata_valid <= line;
      dfi.phy_reset_n <= reset_n; dfi.phy_cke <= cke; rst_n <= $urandom_range(30) > 0;
      for (int w = 0; w < 4; w++) dfi.phy_wrdata[32 * w +: 32] <= $urandom;
      if (field < 12) begin pulse(field, k, from, upto, glitch); pulses[field][told]++; shapes[shape][told]++; end
      @(posedge clk); cycle++;
    end
    clk_stands = 1'b1;                             // the last cycle has been sampled
    #1 same("phy slots that are missing", 64'(phy_want.size()), 64'd0);
  endtask

  // The pins: they change between two edges, or with the rising edge of CK, which still sees the values before it ---------

  longint number = 0;  // of the rising edges of CK so far
  slot_t  held;        // what stands at the pins
  rows_t  pin_rows = '{default: 'x};
  int     dropped = 0; // commands at an edge at which RESET_n falls
  bit     held_known = 1'b0;

  function automatic void pin_edge();
    held.slot = 64'(number);
    number++;
    if (!held_known) return;
    open_row(pin_rows, held);
    pin_want.push_back(held);
    if (held.cs_n === 1'b0) pin_commands.push_back(held);
  endfunction

  task automatic pin_side(int slots, int period);
    for (int k = 0; k < slots; k++) begin
      automatic slot_t s;
      automatic logic [20:0] code = random_slot(s);
      automatic bit   with_edge = k % 7 == 3;
      automatic logic known_reset = number > 6;           // RESET_n is X for the first six slots
      s.reset_n = known_reset ? $urandom_range(9) > 0 : 1'bx;
      if (with_edge) begin
        #((period / 2) * 1ps); pins.ck_t = 1'b1; pins.ck_c = 1'b0;
        if (held.reset_n === 1'b1 && s.reset_n === 1'b0) begin   // the reset comes first (Q-25)
          dropped += int'(held.cs_n === 1'b0); held = '0; held.cs_n = 1'b1; held.cmd = DES;
        end
        pin_edge();
      end
      pins.reset_n = s.reset_n; pins.cke = $urandom_range(9) > 0; pins.odt = 1'($urandom);
      pins.cs_n = s.cs_n; {pins.act_n, pins.bg, pins.ba, pins.a} = code;
      if (with_edge) begin #((period - period / 2) * 1ps); pins.ck_t = 1'b0; pins.ck_c = 1'b1; end
      #((period / 2) * 1ps);
      s.reset_n = pins.reset_n; s.cke = pins.cke; s.odt = pins.odt;
      if (pins.cke === 1'b0) s.cmd = DES;            // the DRAM does not listen
      held = s; held_known = known_reset;
      pin_edge();
      pins.ck_t = 1'b1; pins.ck_c = 1'b0;
      #((period - period / 2) * 1ps);
      pins.ck_t = 1'b0; pins.ck_c = 1'b1;
    end
  endtask

  // The reset of the block takes the pins with it at once (9.1). An ACTIVATE stands before a rising edge of CK, and one edge of a
  // clock with rst_n at 0 comes 1 ps before this edge, with it, or 1 ps after it. Only the last of the three counts (Q-25)
  logic drop_clk = 1'b0, drop_rst_n = 1'b1, drop_1 = 1'b0, drop_2 = 1'b0;
  always @(posedge drop_clk) if (!drop_rst_n) drop_1 <= 1'b1;
  always @(posedge drop_1) drop_2 <= 1'b1;         // a few steps later in the same time, as behind the logic of a PHY
  always @(posedge drop_2) begin pins.reset_n <= 1'b0; pins.cke <= 1'b0; pins.cs_n <= 1'b1; pins.odt <= 1'b0; end

  task automatic reset_at_edge();
    for (int k = 0; k < 6; k++) begin
      automatic int          offset = k % 3 - 1;
      automatic bit          counts = offset > 0;
      automatic int unsigned slots, commands;
      automatic slot_t       last;
      pins.reset_n = 1'b1; pins.cke = 1'b1; pins.cs_n = 1'b1; pins.odt = 1'b0; ck(3, 1250);
      slots = pin_cmds.slot_count; commands = pin_cmds.command_count;
      drop_rst_n = 1'b0; drop_1 = 1'b0; drop_2 = 1'b0;
      pins.cs_n = 1'b0; {pins.act_n, pins.bg, pins.ba, pins.a} = {1'b0, 3'd5, 17'h01234};
      fork
        begin #((625 + offset) * 1ps); drop_clk = 1'b1; #1; drop_rst_n = 1'b1; drop_clk = 1'b0; end
        ck(1, 1250);
      join
      last = pin_cmds.slots[slots % pin_cmds.DEPTH];
      same($sformatf("reset %0d ps from the edge: slots", offset), 64'(pin_cmds.slot_count - slots), 64'd1);
      same($sformatf("reset %0d ps from the edge: commands", offset), 64'(pin_cmds.command_count - commands), 64'(counts));
      same($sformatf("reset %0d ps from the edge: slot", offset), 64'({last.reset_n, last.cke, last.cs_n, last.cmd == ACTIVATE}), counts ? 64'b1101 : 64'b0010);
      ck(k < 3 ? 1 : 4, 1250);                     // one more command after it would count again, but the pins have none
      same($sformatf("reset %0d ps from the edge: commands after it", offset), 64'(pin_cmds.command_count - commands), 64'(counts));
    end
  endtask

  // What a slot cannot say: how long RESET_n and CKE were 0, and how long CK was regular ---------------------------------

  task automatic ck(int clocks, int period);
    repeat (clocks) begin
      #((period / 2) * 1ps); pins.ck_t = 1'b1; pins.ck_c = 1'b0;
      #((period - period / 2) * 1ps); pins.ck_t = 1'b0; pins.ck_c = 1'b1;
    end
  endtask

  task automatic times();
    pins.reset_n = 1'b1; pins.cke = 1'b1; ck(4, 1000);
    pins.reset_n = 1'b0; #3.3; pins.cke = 1'b0; #70.7; pins.reset_n = 1'b1;   // without a clock: both are 0 for 70.7 ns
    #0.1; same("low_ps", 64'(pin_cmds.low_ps), 64'd70_700);
    #12.4; pins.cke = 1'b1; #0.1; same("high_ps", 64'(pin_cmds.high_ps), 64'd12_500);
    pins.cke = 1'b0; #1; pins.reset_n = 1'b0; pins.cke = 1'b1; #5; pins.reset_n = 1'b1;
    #0.1; same("low_ps with CKE at 1", 64'(pin_cmds.low_ps), 64'd0);
    // Two falls without a clock: the next slot has the time of the first one, and the slot after it has none
    begin
      automatic int unsigned n;
      automatic longint      first;
      pins.cke = 1'b0; ck(1, 1000); n = pin_cmds.slot_count;
      #2; pins.reset_n = 1'b0; first = watch.now(); #30; pins.reset_n = 1'b1; #30; pins.reset_n = 1'b0; #30; pins.reset_n = 1'b1;
      ck(2, 1000);
      same("first fall", pin_cmds.slots[n % pin_cmds.DEPTH].reset_ps, 64'(first)); same("last fall", 64'(pin_cmds.reset_fell - first), 64'd60_000);
      same("no fall", pin_cmds.slots[(n + 1) % pin_cmds.DEPTH].reset_ps, 64'd0);
      #100;
    end
    ck(3, 1000); same("clocks after a pause", 64'(pin_cmds.ck_clocks), 64'd2); same("time after a pause", 64'(pin_cmds.ck_ps), 64'd2000);
    ck(7, 1000); same("clocks", 64'(pin_cmds.ck_clocks), 64'd9);
    ck(4, 1100); same("clocks after a change", 64'(pin_cmds.ck_clocks), 64'd3); same("time after a change", 64'(pin_cmds.ck_ps), 64'd3300);
    ck(5, 1110); same("clocks after a change of 1 %", 64'(pin_cmds.ck_clocks), 64'd8);
    #0.5; pins.ck_c = 1'b0; #0.1; pins.ck_t = 1'b1; #0.5; pins.ck_t = 1'b0; pins.ck_c = 1'b1; #0.1;
    same("clocks without CK_c", 64'(pin_cmds.ck_clocks), 64'd0);
  endtask

  // The judge compares these lines with the tables of section 5.3 in the text of the specification
  task automatic numbers();
    automatic limits_t   a = device_limits(1600), b = device_limits(2400);
    automatic settings_t x = pin_settings(1600), y = pin_settings(2400);
    $display("SPEC TXPR %0d %0d", a.txpr, b.txpr); $display("SPEC TMRD %0d %0d", a.tmrd, b.tmrd); $display("SPEC TMOD %0d %0d", a.tmod, b.tmod);
    $display("SPEC TZQINIT %0d %0d", a.tzqinit, b.tzqinit); $display("SPEC TDLLK %0d %0d", a.tdllk, b.tdllk);
    $display("SPEC TRCD %0d %0d", a.trcd, b.trcd); $display("SPEC TRP %0d %0d", a.trp, b.trp); $display("SPEC TRAS %0d %0d", a.tras, b.tras);
    $display("SPEC TRTP %0d %0d", a.trtp, b.trtp); $display("SPEC TRC %0d %0d", a.trc, b.trc); $display("SPEC TWR %0d %0d", a.twr, b.twr);
    $display("SPEC TRFC %0d %0d", a.trfc, b.trfc); $display("SPEC TRRD_S %0d %0d", a.trrd_s, b.trrd_s); $display("SPEC TRRD_L %0d %0d", a.trrd_l, b.trrd_l);
    $display("SPEC TFAW %0d %0d", a.tfaw, b.tfaw); $display("SPEC TCCD_L %0d %0d", a.tccd_l, b.tccd_l); $display("SPEC TWTR_S %0d %0d", a.twtr_s, b.twtr_s);
    $display("SPEC TWTR_L %0d %0d", a.twtr_l, b.twtr_l); $display("SPEC TRTW %0d %0d", a.trtw, b.trtw); $display("SPEC CL %0d %0d", a.cl, b.cl);
    $display("SPEC CWL %0d %0d", a.cwl, b.cwl); $display("SPEC TREFI %0d %0d", a.trefi, b.trefi);
    for (int m = 0; m < 7; m++) $display("SPEC MR%0d %0d %0d", m, x.mode[m], y.mode[m]);
  endtask

  // The clock, with other lengths of the cycle and of the time at 1 now and then. Neither edge but the rising one says where the middle is
  // With +AFTER=<seconds> everything comes that much later. The time in ns has less than 1 ps of room in a real number after 4400 s
  ps_watch watch ();

  task automatic wait_long();
    automatic int seconds = 0;
    if ($value$plusargs("AFTER=%d", seconds)) begin repeat (seconds) #1s; #0.781; end
  endtask

  initial begin
    wait_long();
    #2.5;
    while (!clk_stands) begin
      if ($urandom_range(3) == 0) begin
        case ($urandom_range(2)) 0: period_ps = 5000; 1: period_ps = 4999; default: period_ps = 3334; endcase
        high_ps = period_ps * $urandom_range(60, 40) / 100;
      end
      clk = 1'b1; #(high_ps * 1ps); clk = 1'b0; #((period_ps - high_ps) * 1ps);
    end
  end

  initial begin
    pins.ck_t = 1'b0; pins.ck_c = 1'b1;
    phy_reader.cmds = phy_cmds; pin_reader.cmds = pin_cmds;
    wait_long();
    fork phy_reader.run(); pin_reader.run(); join_none
    fork phy_side(2500); begin pin_side(5000, 1250); pin_side(3000, 833); end join
    #5;
    compare_commands("phy", phy_reader, phy_commands);
    compare_commands("pins", pin_reader, pin_commands);
    same("pin slots that are missing", 64'(pin_want.size()), 64'd0);
    $display("%0d and %0d commands", phy_commands.size(), pin_commands.size());
    disable fork;
    times_only = 1'b1;
    reset_at_edge();
    numbers();
    times();
    // The random parts have met what they are for
    foreach (shapes[f, k]) if (shapes[f][k] == 0 && !(k == 1 && f > 3)) $error("WRONG the pulses of shape %0d never had the result %0d", f, k);
    foreach (pulses[f, k]) if (pulses[f][k] == 0 && !(k == 1 && f == 11))
      $error("WRONG the pulses of field %0d never had the result %0d", f, k);
    if (vague < 20) $error("WRONG only %0d commands with an X or Z in the second half", vague);
    if (checks_of_rows < 20 || dropped < 10) $error("WRONG only %0d open rows and %0d commands at a reset", checks_of_rows, dropped);
    $display("%0d open rows, %0d commands at a reset", checks_of_rows, dropped);
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule

// The time in whole ps
module ps_watch;
  timeunit 1ps; timeprecision 1ps;

  function automatic longint now();
    return longint'($time);
  endfunction
endmodule
