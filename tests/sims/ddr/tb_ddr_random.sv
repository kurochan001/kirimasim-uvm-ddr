// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Random streams of commands through both checkers, with every rule switched on. The generator knows the limits by itself: it
// keeps for each command and each bank the first slot at which each row of the table of section 5.7 allows it, and sends most
// commands in exactly this slot. A legal stream gives no report, and it meets every limit exactly.
//
// Then the generator breaks one rule now and then: it sends a command one slot before the latest of its limits, when no other
// limit is in the way. Exactly this rule is reported, and the stream goes on from there.
module tb;
  timeunit 1ns; timeprecision 1ps;
  import ddr_pkg::*;
  import ddr_rules_pkg::*;
  import slot_driver_pkg::*;
  slot_driver d ();

  localparam int FIRST = int'(TRCD), LAST = int'(TRFC);
  typedef enum int {ACT, RD, WR, PRE, REF, SOFT, KINDS} kind_e;  // SOFT: MRS and ZQCL, which software alone sends

  limits_t  l;
  longint   ready[KINDS][8][LAST+1];   // the first slot that the rule allows, for the command and the bank. REF and SOFT have bank 0
  longint   acts[$];                   // where TFAW of the last ACTIVATEs ends
  bit [7:0] open, touched, vain;
  longint   enabled_at;
  int       paid;                      // REFRESH commands of the block since the enable
  int       planted[RULES];            // violations so far
  int       sent = 0;
  int       grown = 0;                 // how often the debt grew between the disable and the last READ

  function automatic int among(int low, int high); return $urandom_range(high, low); endfunction
  function automatic bit chance(int percent); return $urandom_range(99) < percent; endfunction

  function automatic limits_t random_limits();  // section 4.3, and TRTW of section 5.3
    limits_t r = device_limits(1600);
    int cwls[8] = '{9, 10, 11, 12, 14, 16, 18, 20};
    r.trcd = among(4, 31); r.trp = among(4, 31); r.tras = among(16, 63); r.trtp = among(4, 15);
    r.trc = among(20, 127); r.twr = among(8, 31); r.trfc = among(64, chance(20) ? 1023 : 300);
    r.trrd_s = among(4, 15); r.trrd_l = among(4, 15); r.tfaw = among(16, 63); r.tccd_l = among(4, 15);
    r.twtr_s = among(1, 15); r.twtr_l = among(1, 15); r.cl = among(9, 24);
    do r.cwl = cwls[$urandom_range(7)]; while (r.cwl > r.cl);
    r.trtw = among(r.cl - r.cwl + 6 > 4 ? r.cl - r.cwl + 6 : 4, 31);
    r.trefi = r.trfc / 4 + among(90, 300);
    r.txpr = among(20, 300); r.tmrd = among(4, 12); r.tmod = among(12, 40); r.tzqinit = among(64, 300); r.tdllk = among(100, 500);
    return r;
  endfunction

  // What a command allows later ------------------------------------------------------------------------------------

  function automatic void clear();
    foreach (ready[k, b, r]) ready[k][b][r] = 0;
    acts.delete(); open = '0; touched = '0; vain = '0;
  endfunction

  // With other limits meanwhile an older command may hold for longer
  function automatic void wait_for(kind_e k, int b, rule_e r, longint until_then);
    if (until_then > ready[k][b][r]) ready[k][b][r] = until_then;
  endfunction

  function automatic void closed(int b, longint s);
    wait_for(ACT, b, TRP, s + l.trp); wait_for(REF, 0, TRP_REF, s + l.trp); wait_for(SOFT, 0, TRP_MRS, s + l.trp);
    if (!touched[b]) vain[b] = 1'b1;
    open[b] = 1'b0;
  endfunction

  function automatic void sent_at(longint s, kind_e k, int b);
    sent++;
    if (k != PRE && k != REF && vain != '0) begin  // the rows closed before are not closed for a REFRESH
      for (int o = 0; o < 8; o++) if (vain[o]) d.announce(ROW_UNUSED, s);
      planted[ROW_UNUSED]++;
    end
    if (k != PRE) vain = '0;
    case (k)
      ACT: begin
        ready[RD][b][TRCD] = s + l.trcd; ready[WR][b][TRCD] = s + l.trcd;
        ready[PRE][b][TRAS] = s + l.tras; ready[PRE][b][TRTP] = 0; ready[PRE][b][TWR] = 0;
        wait_for(ACT, b, TRC, s + l.trc); wait_for(REF, 0, TRC_REF, s + l.trc);
        acts.push_back(s + l.tfaw);
        if (acts.size() > 4) void'(acts.pop_front());
        for (int o = 0; o < 8; o++) begin
          if (o != b && o / 4 == b / 4) wait_for(ACT, o, TRRD_L, s + l.trrd_l);
          if (o / 4 != b / 4) wait_for(ACT, o, TRRD_S, s + l.trrd_s);
          if (acts.size() == 4) ready[ACT][o][TFAW] = acts[0];
        end
        open[b] = 1'b1; touched[b] = 1'b0;
      end
      RD: begin
        for (int o = 0; o < 8; o++) begin
          if (o / 4 == b / 4) wait_for(RD, o, TCCD_L_RD, s + l.tccd_l); else wait_for(RD, o, TCCD_S_RD, s + 4);
          wait_for(WR, o, TRTW, s + l.trtw);
        end
        ready[PRE][b][TRTP] = s + l.trtp;
        touched[b] = 1'b1;
      end
      WR: begin
        for (int o = 0; o < 8; o++)
          if (o / 4 == b / 4) begin wait_for(WR, o, TCCD_L_WR, s + l.tccd_l); wait_for(RD, o, TWTR_L, s + l.cwl + 4 + l.twtr_l); end
          else begin wait_for(WR, o, TCCD_S_WR, s + 4); wait_for(RD, o, TWTR_S, s + l.cwl + 4 + l.twtr_s); end
        ready[PRE][b][TWR] = s + l.cwl + 4 + l.twr;
        touched[b] = 1'b1;
      end
      REF: for (int kind = 0; kind < KINDS; kind++) for (int o = 0; o < 8; o++) wait_for(kind_e'(kind), o, TRFC, s + l.trfc);
      default: closed(b, s);
    endcase
  endfunction

  // The latest limit of a command, and the one before it. banks: a PRECHARGE may close several
  task automatic allowed(kind_e k, bit [7:0] banks, output longint first, output longint second, output rule_e rule);
    first = 0; second = 0; rule = TRCD;
    for (int b = 0; b < 8; b++) if (banks[b]) for (int r = FIRST; r <= LAST; r++)
      if (ready[k][b][r] > first) begin second = first; first = ready[k][b][r]; rule = rule_e'(r); end
      else if (ready[k][b][r] > second) second = ready[k][b][r];
  endtask

  task automatic send(longint s, kind_e k, bit [7:0] banks, bit all = 1'b0);
    automatic int b = 0;
    while (b < 7 && !banks[b]) b++;
    if (!(k inside {PRE, REF}) && vain != '0) while (!d.may_announce(s)) s++;  // ROW_UNUSED will be reported
    case (k)
      ACT: d.cmd_at(s, ACTIVATE, b, $urandom_range(16'hffff));
      RD:  d.cmd_at(s, READ, b, $urandom_range(127) << 3);
      WR:  d.cmd_at(s, WRITE, b, $urandom_range(127) << 3);
      REF: begin d.cmd_at(s, REFRESH); paid++; end
      default: if (all) d.cmd_at(s, PRECHARGE_ALL); else d.cmd_at(s, PRECHARGE, b);
    endcase
    if (k == PRE && all) begin sent++; for (int o = 0; o < 8; o++) if (banks[o]) closed(o, s); end
    else sent_at(s, k, b);
  endtask

  task automatic far();  // from the last violation, so that the reports do not mix
    while (!d.may_announce(d.t)) d.idle(1);
  endtask

  // As early as the limits allow, and later now and then
  task automatic send_soon(kind_e k, bit [7:0] banks, bit all = 1'b0);
    longint first, second;
    rule_e  rule;
    allowed(k, banks, first, second, rule);
    if (first < d.t) first = d.t;
    if (chance(12)) first += among(1, 12);
    send(first, k, banks, all);
  endtask

  function automatic int due();  // at the next slot
    return int'((d.t - enabled_at) / (4 * l.trefi)) - paid;
  endfunction

  // Violations -----------------------------------------------------------------------------------------------------------

  // The candidate that breaks the rule which has been broken least
  task automatic break_a_limit(output bit found, input bit only_refresh = 1'b0);
    longint   first, second, at;
    rule_e    rule, best = TRCD;
    kind_e    kind;
    bit [7:0] banks;
    bit       all;
    found = 1'b0;
    for (int k = 0; k < SOFT; k++) for (int b = 0; b < 9; b++) begin  // the block sends no MRS and no ZQCL
      automatic bit [7:0] some = b < 8 ? 8'(1) << b : open;
      automatic bit       fits = 1'b0;
      case (kind_e'(k))
        ACT:    fits = b < 8 && (some & open) == '0 && vain == '0;
        RD, WR: fits = b < 8 && (some & open) != '0 && vain == '0;
        PRE:    fits = (some & ~open) == '0 && (some & ~touched) == '0 && some != '0 && (b < 8 || $countones(open) > 1);
        default: fits = b == 0 && open == '0 && due() > 0;
      endcase
      if (!fits || only_refresh && kind_e'(k) != REF) continue;
      allowed(kind_e'(k), some, first, second, rule);
      if (first - 1 < d.t || first - 1 < second || !d.may_announce(first - 1)) continue;
      if (found && planted[rule] >= planted[best]) continue;
      found = 1'b1; best = rule; kind = kind_e'(k); banks = some; all = b == 8; at = first - 1;
    end
    if (!found) return;
    d.announce(best, at); planted[best]++;
    send(at, kind, banks, all);
  endtask

  // The block ----------------------------------------------------------------------------------------------------------

  task automatic close_all();
    bit [7:0] now;
    while (open != '0) begin
      now = 8'(1) << $urandom_range(7);
      if (chance(25)) send_soon(PRE, open, 1'b1);
      else if ((open & now) != '0) send_soon(PRE, now);
    end
  endtask

  // Now and then a row is opened and closed again just before, so that the ACTIVATE is the latest limit of the REFRESH
  task automatic close_and_refresh(int n, bit wrong = 1'b0);
    bit found;
    // TRC_REF is the latest limit only with a TRC longer than TRAS and TRP together, so such a chance is taken
    automatic bit aim = wrong && planted[TRC_REF] < 5 && l.trc > l.tras + l.trp;
    close_all();
    if (vain != '0 || aim || chance(60)) begin
      automatic bit [7:0] bank = 8'(1) << $urandom_range(7);
      if (vain == '0) begin send_soon(ACT, bank); send_soon(PRE, bank); end
    end
    for (int k = 0; k < n; k++) begin
      found = 1'b0;
      if (wrong && (aim || chance(50))) break_a_limit(found, 1'b1);
      if (!found) send_soon(REF, 8'h01);
    end
    if (wrong && chance(40)) break_a_limit(found);
  endtask

  // A row is opened, read and closed, and opened again, each command as early as it may come. TRC is the latest limit only here.
  // In a wrong stream the last command comes one slot too early
  task automatic row_cycle(bit wrong);
    automatic bit [7:0] bank = 8'(1) << $urandom_range(7);
    automatic kind_e    kinds[4] = '{ACT, RD, PRE, ACT};
    longint first, second;
    rule_e  rule;
    if ((open & bank) != '0 || vain != '0) return;
    foreach (kinds[k]) begin
      allowed(kinds[k], bank, first, second, rule);
      if (wrong && k == 3 && first - 1 >= d.t && first - 1 >= second && d.may_announce(first - 1)) begin d.announce(rule, first - 1); planted[rule]++; first--; end
      send(first > d.t ? first : d.t, kinds[k], bank);
    end
  endtask

  // One command that a block may send, of a kind that this phase of the stream prefers
  task automatic something(int taste);
    automatic int       r = $urandom_range(99);
    automatic bit [7:0] bank = 8'(1) << $urandom_range(7);
    case (taste)
      0: r = r % 60;                                 // rows
      1: r = 60 + r % 40;                            // columns
      2: bank = 8'(1) << $urandom_range(1);          // two banks of one group
      default: ;
    endcase
    if (r < 40) begin if (!open[$clog2(bank)]) send_soon(ACT, bank); end
    else if (r < 55) begin if ((open & touched & bank) != '0) send_soon(PRE, bank); end
    else if (r < 58) begin if (open != '0 && (open & ~touched) == '0) send_soon(PRE, open, 1'b1); end
    else if (r < 60) d.idle($urandom_range(30));
    else if ((open & bank) != '0) send_soon(chance(50) ? RD : WR, bank);
  endtask

  task automatic break_a_state();
    longint   first, second;
    rule_e    rule;
    bit [7:0] bank = 8'(1) << $urandom_range(7);
    kind_e    k = chance(50) ? RD : WR;
    if (vain != '0) return;
    case (due() > 0 && chance(50) ? 2 : $urandom_range(3))
      0: if ((open & touched & bank) != '0) begin
           allowed(ACT, bank, first, second, rule);
           d.until_slot(first > d.t ? first : d.t);
           far(); d.announce(ACT_OPEN, d.t); planted[ACT_OPEN]++; send(d.t, ACT, bank);
         end
      1: if ((open & bank) == '0) begin
           allowed(k, bank, first, second, rule);
           d.until_slot(first > d.t ? first : d.t);
           far(); d.announce(RW_CLOSED, d.t); planted[RW_CLOSED]++; send(d.t, k, bank);
         end
      2: if (open != '0 && due() > 0) begin
           allowed(REF, 8'h01, first, second, rule);
           d.until_slot(first > d.t ? first : d.t);
           far(); d.announce(REF_OPEN, d.t); planted[REF_OPEN]++; send(d.t, REF, 8'h01);
         end
      default: if ((open & ~touched & bank) != '0) send_soon(PRE, bank);  // reported when the next command is no REFRESH
    endcase
  endtask

  // Commands of software on the idle block. The enable may come at `earliest`: after TRFC, TRP, TMOD and TZQINIT
  task automatic software(bit wrong, ref longint earliest);
    longint first, second;
    rule_e  rule;
    d.align(); d.next_busy = 1'b1; d.idle(4);
    if (chance(50)) begin send_soon(REF, 8'h01); if (d.t - 1 + l.trfc > earliest) earliest = d.t - 1 + l.trfc; end
    for (int k = 0; k < 2; k++) begin             // once before MRS, and once before ZQCL
      if (chance(70) || !wrong) begin             // the bank is closed, and the PRECHARGE counts all the same
        allowed(PRE, 8'h01, first, second, rule);
        d.cmd_at(first > d.t ? first : d.t, PRECHARGE, 0); closed(0, d.t - 1); vain = '0;
        if (d.t - 1 + l.trp > earliest) earliest = d.t - 1 + l.trp;
      end
      allowed(SOFT, 8'h01, first, second, rule);
      if (wrong && chance(85) && first - 1 >= d.t && first - 1 >= second && d.may_announce(first - 1)) begin d.announce(rule, first - 1); planted[rule]++; first--; end
      if (first < d.t) first = d.t;
      if (k == 1) begin d.cmd_at(first, ZQCL); d.idle(l.tzqinit - 1); end
      else begin
        d.cmd_at(first, MRS, 3, int'(d.pin_cfg.mode[3])); d.idle(l.tmrd - 1);
        d.cmd(MRS, 6, int'(d.pin_cfg.mode[6])); d.idle(l.tmod - 1);
      end
    end
  endtask

  // A stream: the start, the block at work, and between two times of work software with other limits ------------------------

  task automatic stream(string name, limits_t limits, int speed, int works, int commands, bit wrong, bit vary = 1'b1);
    start_t k;
    int     postpone, taste, last;
    longint earliest;
    bit     found;
    l = limits;
    // The DRAM forgets first. With what it has kept, a shorter interval of the device would be too long already
    d.align(); d.reset_n = 1'b0; d.cke = 1'b0; d.idle(8);
    d.set_speed(speed); d.set_limits(l); d.settle();
    d.phy_cfg.reset_low_ps = 100_000; d.phy_cfg.cke_low_ps = 100_000; d.pin_cfg.reset_low_ps = 100_000; d.pin_cfg.cke_low_ps = 100_000;
    d.pin_cfg.trefi_ps = longint'(l.trefi) * 4 * d.period;
    if (l.trefi == device_limits(speed).trefi) d.pin_cfg.trefi_ps = 7_800_000;
    d.begin_part(name, 1'b0);
    k = d.shortest(); k.reset_low = (k.reset_low + 3) / 4 * 4; k.cke_low = (k.cke_low + 3) / 4 * 4;
    d.start(k);
    d.next_busy = 1'b1;                            // requests always wait, so the refresh may wait too
    clear();
    enabled_at = d.enable_slot; paid = 0;
    for (int w = 0; w < works; w++) begin
      last = sent + commands;
      taste = 3; postpone = among(1, 7);
      while (sent < last) begin
        if (due() >= postpone) begin close_and_refresh(due(), wrong); postpone = among(1, 7); end
        else if (chance(6)) taste = $urandom_range(3);
        else if (chance(4)) row_cycle(wrong);
        else if (due() > 0 && chance(1)) close_and_refresh(1, wrong);
        else if (wrong && chance(4)) break_a_limit(found);
        else if (wrong && chance(1)) break_a_state();
        else something(taste);
      end
      // The end of the work (5.1): all banks closed, the debt paid, and TRC, TRP and TRFC over
      if (vain != '0) send_soon(ACT, vain & -vain);   // the wrong PRECHARGE of break_a_state() is reported now
      d.align(); d.next_enable = 1'b0; d.next_busy = 1'b1; last = due(); d.idle(4);
      // What was outstanding is served first, and the refresh goes on meanwhile: an interval that ends before the last READ counts
      repeat ($urandom_range(40)) something(3);
      for (int b = 0; b < 8; b++) if (open[b] && !touched[b]) send_soon(RD, 8'(1) << b);
      if (due() > last) grown++;
      last = due();
      close_all();
      repeat (last) send_soon(REF, 8'h01);
      begin
        longint act, ref_ready, unused; rule_e rule;
        allowed(REF, 8'h01, ref_ready, unused, rule);
        d.until_slot(ref_ready > d.t ? ref_ready : d.t);
      end
      d.align(); d.next_busy = 1'b0; d.idle(8);
      if (w == works - 1) break;
      // Software, but now and then nothing, so that the distances from before the disable are the longest ones
      earliest = d.t;
      if (!vary || chance(70)) software(wrong, earliest);
      // Other limits, but the same intervals. They come in a cycle in which the block is idle
      d.align(); d.next_busy = 1'b0; d.idle(4);
      if (vary) begin
        automatic limits_t other = random_limits();
        other.trefi = l.trefi; other.tmrd = l.tmrd; other.tmod = l.tmod; other.tzqinit = l.tzqinit; other.tdllk = l.tdllk;
        if (other.trfc / 4 + 90 > other.trefi) other.trfc = l.trfc;
        l = other; d.limits_from_here(l); d.idle(4);
      end
      d.until_slot(earliest > d.t ? earliest : d.t);
      d.align(); enabled_at = d.t; paid = 0; d.next_enable = 1'b1; d.next_busy = 1'b1;
    end
    d.settle();
    d.end_part();
    d.next_busy = 1'b1; d.idle(4);
  endtask

  // A real device, but a register REFRESH that makes the refreshes more frequent
  function automatic limits_t often(int speed);
    often = device_limits(speed);
    often.trefi = 300;
  endfunction

  function automatic void every_limit_met(string name);  // in the last part, at both places
    rule_e rule;
    for (int w = 0; w < 2; w++) for (int r = FIRST; r <= LAST; r++) begin
      rule = rule_e'(r);
      if (d.exact_in_part(w, r) == 0) $error("WRONG %s: the stream never meets %s exactly, place %0d", name, rule.name(), w);
    end
  endfunction

  initial begin
    automatic int    streams = 8, commands = 500;
    automatic rule_e rule;
    void'($value$plusargs("STREAMS=%d", streams));
    d.set_speed(1600); d.set_limits(device_limits(1600));
    d.first_reset();
    stream("legal_1600", often(1600), 1600, 3, 1000, 1'b0, 1'b0); every_limit_met("legal_1600");
    stream("legal_2400", often(2400), 2400, 3, 1000, 1'b0, 1'b0); every_limit_met("legal_2400");
    stream("intervals_1600", device_limits(1600), 1600, 1, 1500, 1'b0, 1'b0);
    stream("intervals_2400", device_limits(2400), 2400, 1, 1500, 1'b0, 1'b0);
    for (int k = 0; k < streams; k++) stream($sformatf("legal_random_%0d", k), random_limits(), k % 2 ? 2400 : 1600, 3, commands / 3, 1'b0);
    stream("wrong_1600", often(1600), 1600, 1, 2000, 1'b1);
    stream("wrong_2400", often(2400), 2400, 1, 2000, 1'b1);
    for (int k = 0; k < streams; k++) stream($sformatf("wrong_random_%0d", k), random_limits(), k % 2 ? 2400 : 1600, 3, commands / 3, 1'b1);
    for (int r = FIRST; r <= LAST; r++) begin
      rule = rule_e'(r);
      $display("RULE %s: planted %0d, exact %0d and %0d, looked at %0d and %0d", rule.name(), planted[r],
        d.u_phy.log.exact[r], d.u_pins.log.exact[r], d.u_phy.log.used[r], d.u_pins.log.used[r]);
      if (planted[r] < 3) $error("WRONG random: %s was broken only %0d times", rule.name(), planted[r]);
    end
    $display("RULE states: %0d ACT_OPEN, %0d RW_CLOSED, %0d REF_OPEN, %0d ROW_UNUSED. %0d commands", planted[ACT_OPEN], planted[RW_CLOSED],
      planted[REF_OPEN], planted[ROW_UNUSED], sent);
    if (planted[ACT_OPEN] == 0 || planted[RW_CLOSED] == 0 || planted[REF_OPEN] == 0 || planted[ROW_UNUSED] == 0) $error("WRONG random: a state was never wrong");
    $display("RULE drain: the debt grew %0d times after the disable", grown);
    if (grown == 0) $error("WRONG random: the debt never grew after the disable");
    d.finish();
  end
endmodule
