// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The rules of ddr_rules that are no distance between two commands: codes and unknown bits (PHY-01), the state of the banks
// (CMD-01, CMD-03), the data slots and the lines at the PHY interface (PHY-03, section 9.3), signals that do not stand still, who
// sends what (EN-07), and when the control goes to software. Each part is right, or breaks one rule. The parts with a phase in the name run in all four.
module tb;
  timeunit 1ns; timeprecision 1ps;
  import ddr_pkg::*;
  import ddr_rules_pkg::*;
  slot_driver d ();

  task automatic open_all();
    for (int b = 0; b < 8; b++) begin d.cmd(ACTIVATE, b, 100 + b); d.idle(9); end
    d.idle(12);
  endtask

  // Codes ----------------------------------------------------------------------------------------------------

  // One slot with this code. Banks 0 to 6 are open for a READ or WRITE, and closed otherwise
  task automatic one_code(string name, bit opened, logic [20:0] code, bit code_wrong, int phase);
    if (code_wrong) d.want(CODE);
    d.begin_part($sformatf("%s_phase_%0d", name, phase));
    if (opened) open_all();
    d.align(); d.idle(phase);
    if (opened && code[16:14] == 3'd5) d.due_rd = 64'hf << d.cl;   // the data slots that belong to it
    if (opened && code[16:14] == 3'd4) d.due_wr = 64'hf << d.cwl;
    d.slot(1'b0, code);
    d.end_part();
  endtask

  task automatic codes(int phase);
    automatic logic [20:0] rd = d.encode(READ, 2, 8 * $urandom_range(127)), wr = d.encode(WRITE, 5, 8 * $urandom_range(127));
    automatic logic [20:0] act = d.encode(ACTIVATE, $urandom_range(7), $urandom_range(16'hffff));
    int bits[7] = '{0, 1, 2, 10, 11, 12, 13};
    one_code("read", 1'b1, rd, 1'b0, phase); one_code("write", 1'b1, wr, 1'b0, phase);
    foreach (bits[k]) begin
      one_code($sformatf("read_a%0d", bits[k]), 1'b1, rd ^ 21'(1 << bits[k]), 1'b1, phase);
      one_code($sformatf("write_a%0d", bits[k]), 1'b1, wr ^ 21'(1 << bits[k]), 1'b1, phase);
    end
    one_code("activate", 1'b0, act, 1'b0, phase);
    one_code("activate_a16", 1'b0, act | 21'h10000, 1'b1, phase);
    one_code("refresh", 1'b0, {1'b1, 3'($urandom), 3'd1, 14'($urandom)}, 1'b0, phase);
    one_code("code_7", 1'b0, {1'b1, 3'($urandom), 3'd7, 14'($urandom)}, 1'b1, phase);
    one_code("zqcl", 1'b0, {1'b1, 3'($urandom), 3'd6, 14'($urandom) | 14'h400}, 1'b0, phase);
    one_code("zq_short", 1'b0, {1'b1, 3'($urandom), 3'd6, 14'($urandom) & 14'h3bff}, 1'b1, phase);
    one_code("mrs_mr7", 1'b0, {1'b1, 3'd7, 3'd0, 14'd0}, 1'b1, phase);
    // Rows of 14 and 15 bits: the bits above are 0 (section 2.4)
    for (int bits14 = 14; bits14 < 16; bits14++) begin
      automatic limits_t l = device_limits(1600);
      l.row_bits = bits14; d.set_limits(l);
      one_code($sformatf("row_of_%0d_bits", bits14), 1'b0, {1'b0, 3'd4, 17'((1 << bits14) - 1)}, 1'b0, phase);
      one_code($sformatf("row_above_%0d_bits", bits14), 1'b0, {1'b0, 3'd4, 17'(1 << bits14)}, 1'b1, phase);
      d.set_limits(device_limits(1600));
    end
  endtask

  // Every bit of a selected slot has to be known, also those that a command does not use
  task automatic unknown_bits();
    for (int k = 0; k < 21; k++) begin
      automatic logic [20:0] code = d.encode(PRECHARGE_ALL, 0, 0);
      code[k] = $urandom_range(1) ? 1'bx : 1'bz;
      d.want(CMD_X);
      d.begin_part($sformatf("unknown_bit_%0d", k));
      d.idle(k); d.slot(1'b0, code);
      d.end_part();
    end
  endtask

  // A control signal is X or Z. The bench writes to the wires after the driver has done so
  task automatic unknown_pins();
    string name[10] = '{"phy_reset_n", "phy_cke", "phy_cs_n", "phy_wrdata_en", "phy_rddata_en", "phy_rddata_valid", "pin_reset_n", "pin_cke", "pin_cs_n", "pin_odt"};
    foreach (name[k]) begin
      d.want(PIN_X, int'(k < 6), int'(k == 0 || k == 1 || k == 2 || k > 5));  // X at the PHY interface goes on to the pins, but for the data slots
      d.begin_part({"unknown_", name[k]});
      d.align();
      case (k)
        0: begin d.reset_n = 1'bx; d.idle(4); d.reset_n = 1'b1; end
        1: begin d.cke = 1'bz; d.idle(4); d.cke = 1'b1; end
        2: begin d.idle(2); d.slot(1'bx, '0); end
        3: begin d.idle(3); d.x_wr = 1'b1; d.idle(1); end
        4: begin d.idle(1); d.x_rd = 1'b1; d.idle(3); end
        5: begin d.x_line = 1'b1; d.idle(4); end
        default: begin
          @(negedge d.pins.ck_t);
          case (k) 6: force d.pins.reset_n = 1'bx; 7: force d.pins.cke = 1'bz; 8: force d.pins.cs_n = 1'bz; default: force d.pins.odt = 1'bx; endcase
          @(posedge d.pins.ck_t); #0.1;
          case (k) 6: release d.pins.reset_n; 7: release d.pins.cke; 8: release d.pins.cs_n; default: release d.pins.odt; endcase
        end
      endcase
      d.end_part();
    end
    d.want(ODT, 0, 1);
    d.begin_part("odt");
    d.idle(3); d.odt = 1'b1; d.idle(5); d.odt = 1'b0;
    d.end_part();
  endtask

  // The state of the banks -----------------------------------------------------------------------------------

  task automatic banks(int b);
    automatic int other = b ^ (1 + $urandom_range(6)), phase = b % 4;
    d.begin_part($sformatf("bank_%0d_right", b));
    d.idle(phase); d.cmd(ACTIVATE, b, 1); d.idle(20); d.cmd(READ, b, 8); d.idle(30); d.cmd(PRECHARGE, b); d.idle(50);
    d.cmd(ACTIVATE, b, 2); d.idle(20); d.cmd(WRITE, b, 8); d.idle(60); d.cmd(PRECHARGE_ALL); d.idle(50); d.cmd(ACTIVATE, b, 3);
    d.end_part();
    d.want(ACT_OPEN);
    d.begin_part($sformatf("bank_%0d_activate_twice", b));
    d.idle(phase); d.cmd(ACTIVATE, b, 1); d.idle(20); d.cmd(READ, b, 8); d.idle(50); d.cmd(ACTIVATE, b, 2);
    d.end_part();
    d.want(RW_CLOSED);
    d.begin_part($sformatf("bank_%0d_read_never_opened", b));
    d.idle(phase); d.cmd(ACTIVATE, other, 1); d.idle(20); d.cmd(READ, b, 8);
    d.end_part();
    d.want(RW_CLOSED);
    d.begin_part($sformatf("bank_%0d_write_after_precharge", b));
    d.idle(phase); d.cmd(ACTIVATE, b, 1); d.idle(8); d.cmd(ACTIVATE, other, 1); d.idle(20); d.cmd(READ, b, 8); d.idle(30);
    d.cmd(PRECHARGE, b); d.idle(30); d.cmd(WRITE, b, 8);
    d.end_part();
    // A PRECHARGE of all banks closes each one
    d.want(RW_CLOSED);
    d.begin_part($sformatf("bank_%0d_read_after_precharge_all", b));
    open_all(); for (int k = 0; k < 8; k++) begin d.cmd(READ, k, 8); d.idle(7); end
    d.idle(30); d.cmd(PRECHARGE_ALL); d.idle(30); d.cmd(READ, b, 8);
    d.end_part();
    for (int k = 0; k < 3; k++) begin
      if (k == 0) d.want(REF_OPEN); else if (k == 1) d.want(MRS_OPEN); else d.want(ZQ_OPEN);
      d.begin_part($sformatf("bank_%0d_open_at_%0d", b, k));
      d.idle(phase); d.cmd(ACTIVATE, b, 1); d.idle(8); d.cmd(ACTIVATE, other, 1); d.idle(20); d.cmd(READ, other, 8); d.idle(30);
      d.cmd(PRECHARGE, other); d.idle(50); d.cmd(k == 0 ? REFRESH : k == 1 ? MRS : ZQCL, 3, 0);
      d.end_part();
    end
    // A row that nobody used, and the REFRESH that excuses it (item CMD-03)
    d.begin_part($sformatf("bank_%0d_vain_before_refresh", b));
    d.idle(phase); d.cmd(ACTIVATE, b, 1); d.idle(8); d.cmd(ACTIVATE, other, 1); d.idle(40);
    d.cmd(PRECHARGE, b); d.idle(3); d.cmd(PRECHARGE_ALL); d.idle(50); d.cmd(REFRESH);
    d.idle(300); d.cmd(ACTIVATE, b, 1);
    d.end_part();
    d.want(ROW_UNUSED);
    d.begin_part($sformatf("bank_%0d_vain", b));
    d.idle(phase); d.cmd(ACTIVATE, b, 1); d.idle(8); d.cmd(ACTIVATE, other, 1); d.idle(40);
    d.cmd(READ, other, 8); d.idle(10); d.cmd(PRECHARGE, b); d.idle(12); d.cmd(READ, other, 16);
    d.idle(20); d.cmd(PRECHARGE_ALL); d.idle(50); d.cmd(REFRESH);
    d.end_part();
    d.want(ROW_UNUSED);
    d.begin_part($sformatf("bank_%0d_vain_all", b));
    d.idle(phase); d.cmd(ACTIVATE, b, 1); d.idle(50); d.cmd(PRECHARGE_ALL); d.idle(50); d.cmd(ACTIVATE, b, 1);
    d.end_part();
  endtask

  // The data slots and the lines ---------------------------------------------------------------------------------

  task automatic data(int phase);
    automatic limits_t l = device_limits(1600);
    for (int write = 0; write < 2; write++) begin
      automatic rule_e    r = write ? WRDATA_EN : RDDATA_EN;
      automatic command_e c = write ? WRITE : READ;
      automatic string    name = {c.name().tolower(), $sformatf("_phase_%0d", phase)};
      automatic int       latency = write ? l.cwl : l.cl;
      d.want_exact(r, 1'b1, 1'b0);
      d.begin_part({name, "_without_a_gap"});
      open_all(); d.align(); d.idle(phase);
      for (int k = 0; k < 5; k++) begin d.cmd(c, k % 2 ? 4 : 0, 8 * k); d.idle(3); end
      d.end_part();
      for (int k = 0; k < 6; k++) begin  // one slot around the four of the line has the wrong value
        d.want(r, 1, 0);
        d.begin_part($sformatf("%s_slot_%0d", name, k));
        open_all(); d.align(); d.idle(phase);
        d.cmd(c, 1, 8); d.idle(latency - 2 + k); if (write) d.flip_wr = 1'b1; else d.flip_rd = 1'b1; d.idle(1);
        d.end_part();
      end
      // The whole burst one clock early and one clock late: a wrong slot on each side
      for (int k = -1; k < 2; k += 2) begin
        d.want(r, 2, 0);
        d.begin_part($sformatf("%s_shifted_%0d", name, k));
        open_all(); d.align(); d.idle(phase);
        if (write) d.cwl += k; else d.cl += k;
        d.line_delay = 2;
        d.cmd(c, 1, 8); d.idle(40);
        d.set_limits(l); d.line_delay = 1;
        d.end_part();
      end
      d.want(r, 1, 0);
      d.begin_part({name, "_without_command"});
      d.align(); d.idle(phase); if (write) d.due_wr = 64'hf; else d.due_rd = 64'hf; d.idle(8);
      d.end_part();
    end
    d.want(MASK_X, 1, 0);
    d.begin_part($sformatf("mask_phase_%0d", phase));
    open_all(); d.align(); d.idle(phase); d.cmd(WRITE, 1, 8); d.idle(l.cwl - 1);
    d.mask[4 * (d.t % 4) + phase] = 1'bx; d.idle(1); d.align(); d.mask = '0;
    d.end_part();
  endtask

  // Every CL and CWL that section 4.3 allows
  task automatic latencies();
    for (int cl = 9; cl <= 24; cl++) begin
      automatic limits_t l = device_limits(1600);
      l.cl = cl; l.cwl = 9 + (cl - 9) % 12; l.trtw = 25;
      d.set_limits(l);
      d.want_exact(RDDATA_EN, 1'b1, 1'b0); d.want_exact(WRDATA_EN, 1'b1, 1'b0);
      d.begin_part($sformatf("cl_%0d_cwl_%0d", cl, l.cwl));
      open_all();
      for (int phase = 0; phase < 4; phase++) begin d.align(); d.idle(phase); d.cmd(READ, 3, 8 * phase); d.idle(60); d.cmd(WRITE, 6, 8 * phase); d.idle(60); end
      d.end_part();
    end
    d.set_limits(device_limits(1600));
  endtask

  task automatic lines(int phase);
    for (int wait_for = 1; wait_for <= 16; wait_for += 5) begin
      if (wait_for == 1) d.want_exact(LINE_EARLY, 1'b1, 1'b0);
      if (wait_for == 16) d.want_exact(LINE_LATE, 1'b1, 1'b0);
      d.begin_part($sformatf("line_after_%0d_phase_%0d", wait_for, phase));
      open_all(); d.align(); d.idle(phase);
      d.line_delay = wait_for;
      for (int k = 0; k < 6; k++) begin d.cmd(READ, k % 2 ? 4 : 0, 8 * k); d.idle(3); end
      d.idle(100);
      d.end_part();
    end
    for (int k = 0; k < 4; k++) begin
      // 0: in the cycle of the last slot, 1: after 17 cycles, 2: after 25 cycles, 3: never. The next READ is not disturbed
      if (k == 0) d.want(LINE_EARLY, 1, 0); else d.want(LINE_LATE, 1, 0);
      d.begin_part($sformatf("line_wrong_%0d_phase_%0d", k, phase));
      open_all(); d.align(); d.idle(phase);
      d.line_delay = k == 0 ? 0 : k == 1 ? 17 : 25; d.cmd(READ, 2, 8); if (k == 3) void'(d.line_cycles.pop_back());
      d.idle(130); d.line_delay = 1; d.cmd(READ, 2, 16); d.idle(30);
      d.end_part();
    end
    for (int k = 0; k < 2; k++) begin  // no line, and a reset in the last cycle in which it may come, or in the next one
      if (k == 1) d.want(LINE_LATE, 1, 0);
      d.begin_part($sformatf("line_reset_%0d_phase_%0d", k, phase));
      open_all(); d.align(); d.idle(phase);
      d.line_delay = 16 + k; d.cmd(READ, 2, 8); d.line_delay = 1;
      d.until_slot(4 * d.line_cycles.pop_back());
      d.reset_n = 1'b0; d.cke = 1'b0; d.idle(24); d.reset_n = 1'b1; d.cke = 1'b1; d.idle(24);
      d.end_part();
    end
    d.want(LINE_NONE, 1, 0);
    d.begin_part($sformatf("line_without_read_phase_%0d", phase));
    open_all(); d.align(); d.idle(phase); d.cmd(READ, 2, 8); d.idle(50); d.line_cycles.push_back(d.t / 4 + 3); d.idle(40);
    d.end_part();
  endtask

  // Each rule of the lines can be off by itself, and the others go on
  task automatic line_switches();
    automatic rules_t on = d.phy_cfg.on, three = rules_from(LINE_EARLY, LINE_NONE);
    for (int set = 0; set < 8; set++) begin
      d.phy_cfg.on = on & ~three | rules_t'(set) << int'(LINE_EARLY);
      for (int k = 0; k < 5; k++) begin        // 0: right, 1: too early, 2: too late, 3: never, 4: without a READ
        automatic rule_e r = k == 1 ? LINE_EARLY : k == 4 ? LINE_NONE : LINE_LATE;
        if (k > 0 && d.phy_cfg.on[r]) d.want(r, 1, 0);
        d.begin_part($sformatf("line_switches_%0d_%0d", set, k));
        open_all(); d.line_delay = k == 1 ? 0 : k == 2 ? 18 : 3; d.cmd(READ, 5, 8);
        if (k == 3) void'(d.line_cycles.pop_back());
        d.idle(130); d.line_delay = 1; d.cmd(READ, 5, 16); d.idle(60);
        if (k == 4) begin d.line_cycles.push_back(d.t / 4 + 3); d.idle(40); end
        d.end_part();
      end
    end
    d.phy_cfg.on = on;
  endtask

  // A signal that changes for a tenth of the cycle after its middle (2.4). Without a command its code is free, and so is data without
  // a data slot
  task automatic pulses();
    for (int k = 0; k < 6; k++) begin
      if (k != 1 && k != 3) d.want(STABLE, 1, 0);
      d.begin_part($sformatf("pulse_%0d", k));
      open_all(); d.align();
      fork
        begin
          case (k)
            2: wait (d.dfi.phy_cs_n[1] === 1'b0);          // a READ in phase 1
            4, 5: wait (d.dfi.phy_wrdata_en[1] === 1'b1);
            default: repeat (4) @(posedge d.clk);
          endcase
          #(2.6 * d.period * 1ps);
          case (k)
            0: d.dfi.phy_cs_n[1] = 1'b0;
            1, 2: d.dfi.phy_a[17] = d.dfi.phy_a[17] === 1'b0;
            3, 4: d.dfi.phy_wrdata[40] = 1'b1;
            5: d.dfi.phy_wrdata_mask[5] = 1'b1;
          endcase
          #(0.4 * d.period * 1ps);
          case (k)
            0: d.dfi.phy_cs_n[1] = 1'b1;
            1, 2: d.dfi.phy_a[17] = d.dfi.phy_a[17] === 1'b0;
            3, 4: d.dfi.phy_wrdata[40] = 1'b0;
            5: d.dfi.phy_wrdata_mask[5] = 1'b0;
          endcase
        end
        begin d.idle(1); if (k == 2) d.cmd(READ, 5, 8); if (k > 3) d.cmd(WRITE, 5, 8); d.idle(80); end
      join
      d.end_part();
    end
  endtask

  // A bit of a REFRESH in phase 1 that is X for 1 ps in the second half of its cycle. 0: A0, which the table leaves open, 1: A0 is X up to
  // the exact middle, 2: just before it, so it is legal, 3: A14, which also has to be stable, 4: A0 without a command
  task automatic vague_bits();
    for (int k = 0; k < 5; k++) begin
      automatic int bit_no = 17 + (k == 3 ? 14 : 0), middle = 2 * d.period;
      if (k inside {0, 1, 3}) d.want(CMD_X, 1, 0);
      if (k == 3) d.want(STABLE, 1, 0);
      d.begin_part($sformatf("vague_bit_%0d", k));
      d.align();
      fork
        begin
          automatic logic was;
          if (k == 4) repeat (3) @(posedge d.clk); else begin wait (d.dfi.phy_cs_n[1] === 1'b0); end
          #1ps; was = d.dfi.phy_a[bit_no];
          #((k == 1 ? middle - 2 : k == 2 ? middle - 3 : middle + 199) * 1ps); d.dfi.phy_a[bit_no] = 1'bx;
          #1ps; d.dfi.phy_a[bit_no] = was;
        end
        begin d.quiet_bits = 1'b1; d.idle(9); if (k < 4) d.cmd(REFRESH); d.idle(400); d.quiet_bits = 1'b0; end
      join
      d.end_part();
    end
  endtask

  // Who sends (2.4, 5.1) --------------------------------------------------------------------------------------------

  task automatic senders(int phase);
    d.next_busy = 1'b0;
    for (int k = 0; k < 4; k++) begin  // the slot before, the first and the last of an idle time, and the slot after it
      if (k == 1 || k == 2) d.want(IDLE_CMD, 1, 0);
      d.begin_part($sformatf("idle_command_%0d_phase_%0d", k, phase));
      d.align(); d.next_busy = 1'b1; d.idle(4);
      if (k == 0) begin d.idle(phase); d.cmd(REFRESH); d.align(); end
      d.next_busy = 1'b0; d.idle(k == 1 ? phase : 40 + phase);
      if (k == 1 || k == 2) d.cmd(REFRESH);
      d.align(); if (k == 2) d.idle(4 * phase);
      if (k == 3) begin d.next_busy = 1'b1; d.idle(phase); d.cmd(REFRESH); d.align(); end
      d.next_busy = 1'b0;
      d.end_part();
    end
    d.next_busy = 1'b0;
    for (int k = 0; k < 4; k++) begin  // MRS and ZQCL: 0 and 1 of the block, 2 while it ends its work, 3 of software
      if (k < 3) d.want(SW_ONLY, 1, 0);
      d.begin_part($sformatf("software_%0d_phase_%0d", k, phase));
      d.align(); d.next_busy = 1'b0; d.next_enable = 1'b1; d.idle(8);
      if (k > 1) begin d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4); end
      if (k == 3) begin d.next_busy = 1'b0; d.idle(4); d.next_busy = 1'b1; d.idle(4); end
      d.idle(phase); d.cmd(k == 1 ? ZQCL : MRS, 3, 0); d.align();
      d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4);
      d.end_part();
    end
    // An idle block closes a bank for a REFRESH alone, and then this comes next, also when a request has come meanwhile (5.6). With a
    // request, 0, nobody can tell. 1: right, 2: right with more PRECHARGE commands, 3 to 5: something else comes
    for (int k = 0; k < 6; k++) begin
      if (k > 2) d.want(REF_NEXT, 1, 0);
      d.begin_part($sformatf("closed_when_idle_%0d_phase_%0d", k, phase));
      d.next_enable = 1'b1; d.next_busy = 1'b1; d.idle(8);
      for (int b = 1; b < 4; b++) begin d.cmd(ACTIVATE, b, 7); d.idle(15); d.cmd(READ, b, 8); d.idle(15); end
      d.idle(40); d.align(); if (k > 0) d.next_busy = 1'b0; d.idle(4 + phase);
      d.cmd(PRECHARGE, 1); if (k == 2) begin d.cmd(PRECHARGE, 2); d.align(); d.next_busy = 1'b1; d.idle(4); d.cmd(PRECHARGE_ALL); end
      d.align(); d.next_busy = 1'b1; d.idle(20);
      case (k)
        0, 3: d.cmd(ACTIVATE, 1, 9);
        4: d.cmd(READ, 2, 16);
        5: d.cmd(WRITE, 3, 16);
        default: begin if (k == 1) begin d.cmd(PRECHARGE_ALL); d.idle(19); end d.cmd(REFRESH); d.idle(299); d.cmd(ACTIVATE, 1, 9); end
      endcase
      d.idle(20); d.cmd(READ, k == 0 || k == 3 || k < 3 ? 1 : 2, 24); d.idle(60); d.align();
      d.next_enable = 1'b0; d.idle(4);
      d.end_part();
    end
    // The block is disabled after such a PRECHARGE and enabled again. The next command of the block counts, and those of software between
    // the two are none of it. 0, 1: an ACTIVATE is the next one, 2: the REFRESH
    for (int k = 0; k < 3; k++) begin
      if (k < 2) d.want(REF_NEXT, 1, 0);
      d.begin_part($sformatf("closed_then_disabled_%0d_phase_%0d", k, phase));
      d.align(); d.next_enable = 1'b1; d.next_busy = 1'b1; d.idle(8); d.cmd(ACTIVATE, 1, 7); d.idle(15); d.cmd(READ, 1, 8); d.idle(43);
      d.align(); d.next_busy = 1'b0; d.idle(4 + phase); d.cmd(PRECHARGE, 1); d.align();
      d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(60); d.next_busy = 1'b0; d.idle(4);
      if (k > 0) begin
        d.next_busy = 1'b1; d.idle(4); d.cmd(PRECHARGE_ALL); d.align(); d.idle(20); d.cmd(REFRESH); d.idle(300); d.align(); d.next_busy = 1'b0; d.idle(4);
      end
      d.next_enable = 1'b1; d.next_busy = 1'b1; d.idle(8 + phase);
      if (k == 2) begin d.cmd(REFRESH); d.idle(299); end
      d.cmd(ACTIVATE, 1, 9); d.idle(15); d.cmd(READ, 1, 24); d.idle(60); d.align();
      d.next_enable = 1'b0; d.idle(4);
      d.end_part();
    end
    // Nothing follows a PRECHARGE of an unused row, and the block says that it has ended its work
    d.want(ROW_UNUSED, 1, 0);
    d.begin_part($sformatf("vain_at_the_end_phase_%0d", phase));
    d.align(); d.next_enable = 1'b1; d.next_busy = 1'b0; d.idle(4 + phase); d.cmd(ACTIVATE, 3, 1); d.idle(40); d.align();
    d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4); d.cmd(PRECHARGE, 3); d.idle(59); d.align(); d.next_busy = 1'b0; d.idle(8);
    d.end_part();
    d.next_busy = 1'b1;
  endtask

  // The block is enabled without a start of the DRAM: PINS is 0, or CKE alone is. Software must not do so (9.2), and a test that does it
  // has to switch the rules of the start off. What the block sends is judged as always. low: 0 RESET_n and CKE are 0, 1 CKE alone
  longint on_at;

  function automatic longint tick(int n);          // the first slot after interval n
    return on_at + 4 * longint'(d.phy_lim.trefi) * n;
  endfunction

  task automatic part_without_start(string name, int low, int phase);
    d.next_enable = 1'b0; d.next_busy = 1'b1;
    d.begin_part($sformatf("%s_%0d_phase_%0d", name, low, phase));
    d.align(); d.reset_n = 1'b0; d.cke = 1'b0; d.next_busy = 1'b0; d.idle(8); d.reset_n = low == 1; d.idle(8);
    d.next_enable = 1'b1; on_at = d.t;
  endtask

  task automatic traffic(int bank);                // each command with its data slots and its line
    d.cmd(ACTIVATE, bank, 7); d.idle(15); d.cmd(READ, bank, 8); d.idle(15); d.cmd(WRITE, bank, 16); d.idle(59);
  endtask

  task automatic without_start(int phase);
    automatic limits_t l = d.phy_lim, usual = l;
    d.settle(); l.trefi = 100; l.trfc = 64; d.set_limits(l);
    d.rules_on(~start_rules());
    for (int low = 0; low < 2; low++) begin
      part_without_start("no_start_refreshed", low, phase);          // each REFRESH in the cycle after the end of its interval
      for (int n = 1; n < 11; n++) d.cmd_at(tick(n) + 4 + phase, REFRESH);
      d.end_part();
      d.want(REF_IDLE, 1, 0);
      part_without_start("no_start_idle_late", low, phase);
      d.cmd_at(tick(1) + 4 * 40 + phase, REFRESH);
      d.end_part();
      d.want(REF_IDLE, 1, 0); d.want(REF_URGENT, 1, 0); d.want(REF_DEBT, 1, 0); d.want(REF_GAP, 1, 0);
      part_without_start("no_start_never", low, phase);
      d.until_slot(tick(9) + 40);
      d.end_part();
      d.want(REF_EARLY, 1, 0);
      part_without_start("no_start_early", low, phase);
      d.cmd_at(tick(1) - 4 + phase, REFRESH);
      d.end_part();
      for (int late = 0; late < 2; late++) begin
        d.next_enable = 1'b0; d.next_busy = 1'b1; d.settle(); d.postpone = 3'd0;
        if (late) d.want(REF_URGENT, 1, 0);
        part_without_start($sformatf("no_start_urgent_%0d", late), low, phase);
        d.next_busy = 1'b1; d.cmd_at(tick(1) + 4 * (39 + late) + phase, REFRESH);
        d.end_part();
      end
      d.next_enable = 1'b0; d.next_busy = 1'b1; d.settle(); d.postpone = 3'd7;
      d.want(TRCD, 1, 0);
      part_without_start("no_start_trcd", low, phase);
      d.next_busy = 1'b1; d.idle(8 + phase); d.cmd(ACTIVATE, 1, 7); d.idle(d.phy_lim.trcd - 2); d.cmd(READ, 1, 8); d.idle(40);
      d.end_part();
      // Traffic before and after a disable, and after the next enable. The bank of the last ACTIVATE is closed by then
      part_without_start("no_start_traffic", low, phase);
      d.next_busy = 1'b1; d.idle(8 + phase); traffic(1); d.align();
      d.next_enable = 1'b0; d.idle(4 + phase); traffic(2); d.cmd(PRECHARGE_ALL); d.idle(40); d.align();
      d.next_busy = 1'b0; d.idle(8); d.next_enable = 1'b1; d.next_busy = 1'b1; d.idle(8 + phase); traffic(2);
      d.end_part();
    end
    // A reset of the block with RESET_n at 0 already: no pin shows it, but the block is disabled and idle at once. What was open is closed
    part_without_start("no_start_block_reset", 0, phase);
    d.next_busy = 1'b1; d.idle(8 + phase); traffic(1); d.cmd(READ, 1, 8); d.align();
    d.next_enable = 1'b0; d.next_busy = 1'b0; d.due_rd = '0; d.line_cycles.delete(); d.idle(40);
    d.next_enable = 1'b1; d.next_busy = 1'b1; d.idle(8 + phase); traffic(1);
    d.end_part();
    d.align(); d.next_enable = 1'b0; d.next_busy = 1'b0; d.idle(8); d.next_busy = 1'b1; d.settle(); d.set_limits(usual);
    d.rules_on(~(start_rules() | refresh_rules()) | rules_from(CMD_CKE, CMD_CKE));
  endtask

  // The control goes to software TRC after the last ACTIVATE, TRP after the last PRECHARGE and TRFC after the last REFRESH (5.1), and the
  // commands of software stand in phase 0 (5.2)
  task automatic hands_over(int phase);
    automatic limits_t l = device_limits(1600), kept = l;
    automatic rules_t  on = d.phy_cfg.on;
    for (int k = 0; k < 4; k++) for (int early = 0; early < 2; early++) begin
      automatic longint at, limit;
      automatic command_e c = k == 0 ? ACTIVATE : k == 3 ? REFRESH : k == 1 ? PRECHARGE : PRECHARGE_ALL;
      l.trc = k == 0 ? 80 + $urandom_range(3) : 20; l.trp = k inside {1, 2} ? 60 + $urandom_range(3) : 11; l.trfc = k == 3 ? 100 + $urandom_range(3) : 64;
      d.set_limits(l);
      limit = k == 0 ? l.trc : k == 3 ? l.trfc : l.trp;
      if (early) d.want(HANDOVER, 1, 0); else if ((phase + limit) % 4 == 0) d.want_exact(HANDOVER, 1'b1, 1'b0);
      d.begin_part($sformatf("handover_%s_%0d_early_%0d_phase_%0d", c.name(), limit, early, phase));
      d.next_enable = 1'b1; d.idle(8);
      if (k < 3) begin d.cmd(ACTIVATE, 5, 1); d.idle(15); d.cmd(READ, 5, 8); d.idle(63); end
      d.align(); d.idle(phase);
      if (k == 0) begin d.cmd(PRECHARGE, 5); d.idle(19); end
      at = d.t; d.cmd(c, 5, 1);
      if (k == 0) begin d.idle(11); d.cmd(READ, 5, 8); d.idle(15); d.cmd(PRECHARGE, 5); end
      d.align(); d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4);
      d.until_slot((at + limit + 3) / 4 * 4 - 4 * early); d.next_busy = 1'b0; d.idle(8);
      d.end_part();
      d.next_busy = 1'b1;
    end
    d.set_limits(kept);
    d.want(HANDOVER, 2, 0);                        // TRC and TRP at one time, with the limits of the device
    d.begin_part($sformatf("handover_both_phase_%0d", phase));
    d.next_enable = 1'b1; d.idle(8); d.cmd(ACTIVATE, 5, 1); d.idle(11); d.cmd(READ, 5, 8); d.align(); d.idle(8);
    d.next_enable = 1'b0; d.phy_cfg.on[TRAS] = 1'b0; d.pin_cfg.on[TRAS] = 1'b0; d.idle(4); d.cmd(PRECHARGE, 5); d.align(); d.next_busy = 1'b0; d.idle(8);
    d.end_part();
    d.next_busy = 1'b1;
    d.any_phase = 1'b0; d.phy_cfg.on = on; d.phy_cfg.on[SW_PHASE] = 1'b1; d.pin_cfg.on[TRAS] = 1'b1;
    if (phase != 0) d.want(SW_PHASE, 2, 0);
    d.begin_part($sformatf("software_in_phase_%0d", phase));
    d.idle(phase); d.cmd(REFRESH); d.idle(399); d.cmd(PRECHARGE_ALL); d.align();
    d.end_part();
    d.any_phase = 1'b1; d.phy_cfg.on = on;
  endtask

  initial begin
    d.set_speed(1600); d.set_limits(device_limits(1600));
    d.rules_on(~(start_rules() | refresh_rules()) | rules_from(CMD_CKE, CMD_CKE));
    d.first_reset();
    for (int phase = 0; phase < 4; phase++) begin codes(phase); data(phase); lines(phase); senders(phase); hands_over(phase); without_start(phase); end
    line_switches();
    pulses(); vague_bits();
    unknown_bits();
    unknown_pins();
    for (int b = 0; b < 8; b++) banks(b);
    latencies();
    d.finish();
  end
endmodule
