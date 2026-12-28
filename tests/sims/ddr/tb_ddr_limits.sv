// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Every smallest distance of section 5.7, at the PHY interface and at the pins: at the limit, where nothing may be
// reported, and one clock below, where exactly the rule of this limit may be. The first command of the pair stands in each
// phase. The limit is that of DDR4-1600, of DDR4-2400 and of random settings inside section 4.3, and all other limits are as small
// as they can be (1), or as large as they can be where they belong to the other group.
// Then the registers change between the two commands: the limit of the time of the first one holds (5.7#23).
module tb;
  timeunit 1ns; timeprecision 1ps;
  import ddr_pkg::*;
  import ddr_rules_pkg::*;
  slot_driver d ();

  function automatic int among(int low, int high); return $urandom_range(high, low); endfunction

  function automatic limits_t random_limits();  // section 4.3, and TRTW of section 5.3
    limits_t l = device_limits(1600);
    int cwls[8] = '{9, 10, 11, 12, 14, 16, 18, 20};
    l.trcd = among(4, 31); l.trp = among(4, 31); l.tras = among(16, 63); l.trtp = among(4, 15);
    l.trc = among(20, 127); l.twr = among(8, 31); l.trfc = among(64, 1023);
    l.trrd_s = among(4, 15); l.trrd_l = among(4, 15); l.tfaw = among(16, 63); l.tccd_l = among(4, 15);
    l.twtr_s = among(1, 15); l.twtr_l = among(1, 15);
    l.cl = among(9, 24);
    do l.cwl = cwls[$urandom_range(7)]; while (l.cwl > l.cl);
    l.trtw = among(l.cl - l.cwl + 6 > 4 ? l.cl - l.cwl + 6 : 4, 31);
    return l;
  endfunction

  // The limit of one rule stays, and the others leave it alone
  function automatic limits_t alone(rule_e r, limits_t l);
    limits_t o = l;
    o.trcd = 1; o.trp = 1; o.tras = 1; o.trtp = 1; o.trc = 1; o.trfc = 1; o.trrd_s = 1; o.trrd_l = 1; o.tfaw = 1; o.tccd_l = 1; o.trtw = 1;
    o.twr = -o.cwl - 3; o.twtr_s = -o.cwl - 3; o.twtr_l = -o.cwl - 3;
    case (r)
      TRCD: o.trcd = l.trcd;
      TRAS: o.tras = l.tras;
      TRC, TRC_REF: o.trc = l.trc;
      TRRD_L: begin o.trrd_l = l.trrd_l; o.trrd_s = 15; end
      TRRD_S: begin o.trrd_s = l.trrd_s; o.trrd_l = 15; end
      TFAW: o.tfaw = l.tfaw;
      TRP, TRP_REF, TRP_MRS: o.trp = l.trp;
      TCCD_L_RD, TCCD_L_WR: o.tccd_l = l.tccd_l;
      TCCD_S_RD, TCCD_S_WR: o.tccd_l = 15;
      TRTW: o.trtw = l.trtw;
      TWTR_L: begin o.twtr_l = l.twtr_l; o.twtr_s = 15; end
      TWTR_S: begin o.twtr_s = l.twtr_s; o.twtr_l = 15; end
      TRTP: o.trtp = l.trtp;
      TWR: o.twr = l.twr;
      TRFC: o.trfc = l.trfc;
      default: ;
    endcase
    return o;
  endfunction

  function automatic int limit_of(rule_e r, limits_t l);
    case (r)
      TRCD: return l.trcd;            TRAS: return l.tras;            TRC, TRC_REF: return l.trc;
      TRRD_L: return l.trrd_l;        TRRD_S: return l.trrd_s;        TFAW: return l.tfaw;
      TRP, TRP_REF, TRP_MRS: return l.trp;  TCCD_L_RD, TCCD_L_WR: return l.tccd_l;
      TCCD_S_RD, TCCD_S_WR: return 4; TRTW: return l.trtw;            TRTP: return l.trtp;
      TWTR_L: return l.cwl + 4 + l.twtr_l;  TWTR_S: return l.cwl + 4 + l.twtr_s;  TWR: return l.cwl + 4 + l.twr;
      TRFC: return l.trfc;            default: return 0;
    endcase
  endfunction

  function automatic int variants(rule_e r);
    case (r)
      TRCD, TRAS, TRC, TRP, TRP_REF, TCCD_L_RD, TCCD_L_WR, TRTW, TWTR_L, TRTP, TWR: return 2;
      TRC_REF, TFAW: return 3;
      TRFC, TRP_MRS: return 5;
      default: return 1;
    endcase
  endfunction

  // Two commands that are n clocks apart, with what has to come before the first one. The first stands in this phase
  task pair(rule_e r, int variant, int n, int phase);
    automatic int b = $urandom_range(7), g = b & 4, same = g | ((b + 1 + $urandom_range(2)) & 3), other = (g ^ 4) | $urandom_range(3);
    automatic int row = $urandom_range(16'hffff), col = $urandom_range(127) << 3;
    automatic longint s;
    d.align();
    s = d.t + 64 + phase;
    case (r)
      TRCD: begin d.cmd_at(s, ACTIVATE, b, row); d.cmd_at(s + n, variant ? WRITE : READ, b, col); end
      TRAS: begin d.cmd_at(s, ACTIVATE, b, row); d.cmd(READ, b, col); d.cmd_at(s + n, variant ? PRECHARGE_ALL : PRECHARGE, b); end
      TRC:  begin d.cmd_at(s, ACTIVATE, b, row); d.cmd(WRITE, b, col); d.cmd(variant ? PRECHARGE_ALL : PRECHARGE, b); d.cmd_at(s + n, ACTIVATE, b, row); end
      TRC_REF: begin
        if (variant == 2) begin d.cmd_at(s - 9, ACTIVATE, other, row); d.cmd(READ, other, col); end   // an older one in another bank
        d.cmd_at(s, ACTIVATE, b, row); d.cmd(READ, b, col); d.cmd(variant ? PRECHARGE_ALL : PRECHARGE, b);
        d.cmd_at(s + n, REFRESH);
      end
      TRRD_L: begin d.cmd_at(s, ACTIVATE, b, row); d.cmd_at(s + n, ACTIVATE, same, row); end
      TRRD_S: begin d.cmd_at(s, ACTIVATE, b, row); d.cmd_at(s + n, ACTIVATE, other, row); end
      TFAW: begin                                                                                      // five banks in some order
        d.cmd_at(s, ACTIVATE, b, row); d.cmd_at(s + 4, ACTIVATE, variant == 1 ? same : other, row);
        d.cmd_at(s + (variant == 2 ? 5 : 8), ACTIVATE, g ^ 4 | (other + 1) & 3, row); d.cmd_at(s + 12, ACTIVATE, g ^ 4 | (other + 2) & 3, row);
        d.cmd_at(s + n, ACTIVATE, g ^ 4 | (other + 3) & 3, row);
      end
      TRP: begin
        d.cmd_at(s - 40, ACTIVATE, b, row); d.cmd(READ, b, col); d.cmd(ACTIVATE, same, row); d.cmd(WRITE, same, col);
        d.cmd_at(s, variant ? PRECHARGE_ALL : PRECHARGE, b); d.cmd_at(s + n, ACTIVATE, b, row);
      end
      TRP_REF: begin
        d.cmd_at(s - 40, ACTIVATE, b, row); d.cmd(READ, b, col); d.cmd(ACTIVATE, same, row); d.cmd(WRITE, same, col);
        if (!variant) d.cmd(PRECHARGE, same);
        d.cmd_at(s, variant ? PRECHARGE_ALL : PRECHARGE, b); d.cmd_at(s + n, REFRESH);
      end
      TRP_MRS: begin  // from one open bank, from all banks, and from one that is closed already
        d.cmd_at(s - 40, ACTIVATE, b, row); d.cmd(READ, b, col); d.cmd(ACTIVATE, same, row); d.cmd(WRITE, same, col);
        if (variant < 2) d.cmd(PRECHARGE, same); else if (variant == 4) d.cmd(PRECHARGE_ALL);
        d.cmd_at(s, variant == 2 || variant == 3 ? PRECHARGE_ALL : PRECHARGE, b);
        if (variant % 2 == 1) d.cmd_at(s + n, ZQCL); else d.cmd_at(s + n, MRS, 3, 0);
      end
      TRFC: begin
        d.cmd_at(s, REFRESH);
        case (variant)
          0: d.cmd_at(s + n, ACTIVATE, b, row);
          1: d.cmd_at(s + n, REFRESH);
          2: d.cmd_at(s + n, PRECHARGE, b);
          3: d.cmd_at(s + n, MRS, 3, 0);
          default: d.cmd_at(s + n, ZQCL);
        endcase
      end
      default: begin  // two columns, or a column and a PRECHARGE. Three banks are open
        d.cmd_at(s - 40, ACTIVATE, b, row); d.cmd(ACTIVATE, same, row); d.cmd(ACTIVATE, other, row);
        case (r)
          TCCD_L_RD: begin d.cmd_at(s, READ, b, col); d.cmd_at(s + n, READ, variant ? same : b, col); end
          TCCD_L_WR: begin d.cmd_at(s, WRITE, b, col); d.cmd_at(s + n, WRITE, variant ? same : b, col); end
          TCCD_S_RD: begin d.cmd_at(s, READ, b, col); d.cmd_at(s + n, READ, other, col); end
          TCCD_S_WR: begin d.cmd_at(s, WRITE, b, col); d.cmd_at(s + n, WRITE, other, col); end
          TRTW:      begin d.cmd_at(s, READ, b, col); d.cmd_at(s + n, WRITE, variant ? other : same, col); end
          TWTR_L:    begin d.cmd_at(s, WRITE, b, col); d.cmd_at(s + n, READ, variant ? same : b, col); end
          TWTR_S:    begin d.cmd_at(s, WRITE, b, col); d.cmd_at(s + n, READ, other, col); end
          TRTP:      begin if (variant) begin d.cmd_at(s - 30, READ, same, col); d.cmd_at(s - 26, READ, other, col); end
                           d.cmd_at(s, READ, b, col); d.cmd_at(s + n, variant ? PRECHARGE_ALL : PRECHARGE, b); end
          TWR:       begin if (variant) begin d.cmd_at(s - 30, READ, same, col); d.cmd_at(s - 26, READ, other, col); end
                           d.cmd_at(s, WRITE, b, col); d.cmd_at(s + n, variant ? PRECHARGE_ALL : PRECHARGE, b); end
          default: ;
        endcase
      end
    endcase
  endtask

  task every_limit(string name, limits_t l);
    automatic rule_e r;
    for (int k = int'(TRCD); k <= int'(TRFC); k++) begin
      r = rule_e'(k);
      d.set_limits(alone(r, l));
      for (int v = 0; v < variants(r); v++) for (int phase = 0; phase < 4; phase++) begin
        automatic int limit = limit_of(r, l);
        d.want_exact(r);
        d.begin_part($sformatf("%s_%s_%0d_phase_%0d_at", name, r.name(), v, phase));
        pair(r, v, limit, phase);
        d.end_part();
        d.want(r);
        d.begin_part($sformatf("%s_%s_%0d_phase_%0d_below", name, r.name(), v, phase));
        pair(r, v, limit - 1, phase);
        d.end_part();
        d.says($sformatf(" %0d clocks after", limit - 1));
        d.says($sformatf(" the limit is %0d", limit));
      end
    end
  endtask

  // A distance keeps the limit that the registers had at its first command (5.7#23) ------------------------------------------

  function automatic limits_t none();  // every limit is 1
    return alone(ENABLE_EARLY, device_limits(1600));
  endfunction

  function automatic limits_t with_limit(rule_e r, int limit, bit by_cwl);  // by_cwl: CWL makes the difference
    automatic limits_t l = none();
    if (by_cwl) l.cwl = limit - 20;
    case (r)
      TRCD: l.trcd = limit;             TRAS: l.tras = limit;             TRC, TRC_REF: l.trc = limit;
      TRRD_L: l.trrd_l = limit;         TRRD_S: l.trrd_s = limit;         TFAW: l.tfaw = limit;
      TRP, TRP_REF, TRP_MRS: l.trp = limit;                               TCCD_L_RD, TCCD_L_WR: l.tccd_l = limit;
      TRTW: l.trtw = limit;             TRTP: l.trtp = limit;             TRFC: l.trfc = limit;
      TWTR_L: l.twtr_l = limit - 4 - l.cwl;  TWTR_S: l.twtr_s = limit - 4 - l.cwl;  TWR: l.twr = limit - 4 - l.cwl;
      default: ;
    endcase
    // What the rule leaves alone stays out of its way with the other CWL too
    if (by_cwl) begin
      if (r != TWR) l.twr = -l.cwl - 3;
      if (r != TWTR_L) l.twtr_l = -l.cwl - 3;
      if (r != TWTR_S) l.twtr_s = -l.cwl - 3;
    end
    return l;
  endfunction

  function automatic bit inside_a_row(rule_e r);  // the second command needs the row that the first one has used
    return r inside {TRCD, TRAS, TRTP, TWR};
  endfunction

  // The first command under one limit, the second one n clocks later under another. Between them the block is disabled, closes
  // its banks and is idle for a cycle, in which the registers change. Four rules need an open row, which no idle block has, so
  // there the limits change without a disable
  task automatic across(rule_e r, int old, int next, int n, int phase, bit by_cwl = 1'b0);
    automatic int     b = 2, same = 1, other = 6;
    automatic longint s;
    d.set_limits(none());                         // what prepares the first command is in nobody's way
    if (n < old) d.want(r); else d.want_exact(r);
    d.begin_part($sformatf("%s_%s%0d_then_%0d_after_%0d_phase_%0d", r.name(), by_cwl ? "cwl_" : "old_", old, next, n, phase));
    d.align(); d.next_enable = 1'b1; d.next_busy = 1'b1; d.idle(8);
    s = d.t + 60 + phase;
    d.cmd_at(s - 32, ACTIVATE, b, 7);
    if (!(r inside {TRRD_L, TRRD_S, TFAW})) begin
      d.cmd(ACTIVATE, same, 7); d.cmd(ACTIVATE, other, 7); d.cmd(READ, same, 8); d.idle(4); d.cmd(READ, other, 8); d.idle(4);
    end
    if (r inside {TRCD, TRAS, TRC, TRC_REF, TRRD_L, TRRD_S, TFAW, TRFC, TRP, TRP_REF, TRP_MRS}) begin d.cmd(READ, b, 8); d.cmd_at(s - 8, PRECHARGE_ALL); end
    d.until_slot(s - phase - 4); d.limits_from_here(with_limit(r, old, by_cwl));
    case (r)
      TRCD, TRAS, TRC, TRC_REF, TRRD_L, TRRD_S: begin d.cmd_at(s, ACTIVATE, b, 9); if (r != TRCD) d.cmd(READ, b, 8); end
      TFAW: begin
        d.cmd_at(s, ACTIVATE, b, 9); d.cmd(ACTIVATE, same, 9); d.cmd(ACTIVATE, other, 9); d.cmd(ACTIVATE, 4, 9);
        d.cmd(READ, b, 8); d.cmd(READ, same, 8); d.idle(4); d.cmd(READ, other, 8); d.cmd(READ, 4, 8);
      end
      TRP, TRP_REF, TRP_MRS: d.cmd_at(s, PRECHARGE, b);
      TRFC: d.cmd_at(s, REFRESH);
      TCCD_L_WR, TWTR_L, TWTR_S, TWR: d.cmd_at(s, WRITE, b, 8);
      default: d.cmd_at(s, READ, b, 8);
    endcase
    if (inside_a_row(r)) begin d.align(); d.limits_from_here(with_limit(r, next, by_cwl)); end
    else begin
      if (!(r inside {TRP, TRP_REF, TRP_MRS, TRFC})) d.cmd(PRECHARGE_ALL);
      d.align(); d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4);
      d.next_busy = 1'b0; d.idle(4);
      d.limits_from_here(with_limit(r, next, by_cwl)); d.idle(4);
      if (r inside {TRC_REF, TRP_REF, TRP_MRS}) d.next_busy = 1'b1;  // a command of software
      else begin d.next_enable = 1'b1; d.next_busy = 1'b1; end
      d.idle(1);
    end
    case (r)
      TRCD: d.cmd_at(s + n, READ, b, 8);
      TRAS, TRTP, TWR: d.cmd_at(s + n, PRECHARGE, b);
      TRC, TRP, TRFC: d.cmd_at(s + n, ACTIVATE, b, 11);
      TRRD_L: d.cmd_at(s + n, ACTIVATE, same, 11);
      TRRD_S, TFAW: d.cmd_at(s + n, ACTIVATE, r == TFAW ? 5 : other, 11);
      TRC_REF, TRP_REF: d.cmd_at(s + n, REFRESH);
      TRP_MRS: d.cmd_at(s + n, phase % 2 ? ZQCL : MRS, 3, 0);
      TCCD_L_RD, TWTR_L: begin d.cmd_at(s + n - 1, ACTIVATE, same, 11); d.cmd(READ, same, 8); end
      TCCD_L_WR: begin d.cmd_at(s + n - 1, ACTIVATE, same, 11); d.cmd(WRITE, same, 8); end
      TRTW: begin d.cmd_at(s + n - 1, ACTIVATE, other, 11); d.cmd(WRITE, other, 8); end
      default: begin d.cmd_at(s + n - 1, ACTIVATE, other, 11); d.cmd(READ, other, 8); end  // TWTR_S
    endcase
    d.end_part();
    if (n < old) begin d.says($sformatf(" %0d clocks after", n)); d.says($sformatf(" the limit is %0d", old)); end
    d.align(); d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4);
  endtask

  task automatic every_change();
    automatic rule_e r;
    for (int k = int'(TRCD); k <= int'(TRFC); k++) begin
      r = rule_e'(k);
      if (!(r inside {TCCD_S_RD, TCCD_S_WR})) for (int phase = 0; phase < 4; phase++) begin  // these two are no field: 4 always
        across(r, 60, 90, 60, phase); across(r, 60, 90, 59, phase);
        across(r, 60, 20, 60, phase); across(r, 60, 20, 59, phase);
        if (r inside {TWTR_L, TWTR_S, TWR}) begin
          across(r, 60, 70, 60, phase, 1'b1); across(r, 60, 70, 59, phase, 1'b1);
          across(r, 60, 50, 60, phase, 1'b1); across(r, 60, 50, 59, phase, 1'b1);
        end
      end
    end
  endtask

  // Two first commands in different banks, and the registers become smaller between them: the older one holds for longer
  task automatic older_holds(rule_e r, int n);
    automatic longint s;
    d.set_limits(none());
    if (n < 50) d.want(r); else d.want_exact(r);
    d.begin_part($sformatf("%s_older_holds_after_%0d", r.name(), n));
    d.align(); s = d.t + 40;
    d.cmd_at(s - 20, ACTIVATE, 0, 7); d.cmd(ACTIVATE, 5, 7); d.cmd(READ, 0, 8); d.idle(4); d.cmd(READ, 5, 8);
    if (r == TRC_REF) d.cmd(PRECHARGE_ALL);
    d.until_slot(s - 4); d.limits_from_here(with_limit(r, 50, 1'b0));
    if (r == TRC_REF) begin d.cmd_at(s, ACTIVATE, 0, 9); d.cmd(READ, 0, 8); d.cmd(PRECHARGE, 0); end
    else if (r == TRTW) d.cmd_at(s, READ, 0, 8);
    else d.cmd_at(s, PRECHARGE, 0);
    d.align(); d.limits_from_here(with_limit(r, 5, 1'b0)); d.idle(4);
    case (r)
      TRC_REF: begin d.cmd(ACTIVATE, 5, 9); d.cmd(READ, 5, 8); d.cmd(PRECHARGE, 5); d.cmd_at(s + n, REFRESH); end
      TRTW:    begin d.cmd(READ, 5, 8); d.cmd_at(s + n, WRITE, 5, 8); end
      TRP_REF: begin d.cmd(PRECHARGE, 5); d.cmd_at(s + n, REFRESH); end
      default: begin d.cmd(PRECHARGE, 5); d.cmd_at(s + n, MRS, 3, 0); end
    endcase
    d.end_part();
    if (n < 50) begin d.says($sformatf(" %0d clocks after", n)); d.says(" the limit is 50"); end
  endtask

  // Software sends its commands in phase 0 (5.2), so with a TRP of 11 the distances are 8, which is too short, and 12
  task automatic in_phase_0(bit zqcl, bit all, int n);
    automatic command_e c = MRS, p = PRECHARGE;
    automatic limits_t l = none();
    l.trp = 11; d.set_limits(l);
    if (n < 11) d.want(TRP_MRS);
    if (zqcl) c = ZQCL;
    if (all) p = PRECHARGE_ALL;
    d.begin_part($sformatf("software_%s_%0d_after_%s", c.name(), n, p.name()));
    d.cmd(ACTIVATE, 1, 5); d.idle(3); d.cmd(READ, 1, 8); d.idle(40); d.align();
    d.cmd(p, 1); d.idle(n - 1); d.cmd(c, 3, 0);
    d.end_part();
  endtask

  // A PRECHARGE of all banks counts for the open ones alone, so with all banks closed nothing begins
  task automatic nothing_to_close();
    automatic limits_t l = none();
    l.trp = 30; d.set_limits(l);
    d.begin_part("precharge_all_of_closed_banks");
    d.cmd(PRECHARGE_ALL); d.cmd(MRS, 3, 0); d.cmd(PRECHARGE_ALL); d.cmd(ZQCL); d.cmd(PRECHARGE_ALL); d.cmd(REFRESH);
    d.cmd(PRECHARGE_ALL); d.cmd(ACTIVATE, 3, 5);
    d.end_part();
  endtask

  // With a TRFC as long as those of a device
  task changed_trfc(int first, int second, int n, bit wrong);
    automatic limits_t l = alone(TRFC, device_limits(1600));
    l.trfc = first; d.set_limits(l);
    if (wrong) d.want(TRFC); else d.want_exact(TRFC);
    d.begin_part($sformatf("trfc_%0d_then_%0d_after_%0d", first, second, n));
    d.align();
    d.cmd(REFRESH);
    d.settle();
    l.trfc = second; d.set_limits(l);
    d.cmd_at(d.t - d.t % 4 + n - 24, ACTIVATE, 2, 5);  // settle() has taken 24 slots with the REFRESH
    d.end_part();
  endtask

  initial begin
    automatic int random = 3;
    void'($value$plusargs("RANDOM=%d", random));
    d.set_speed(1600); d.set_limits(device_limits(1600));
    // To change a limit between two commands the block goes idle long before the limit is over, so HANDOVER is off
    d.rules_on(~(start_rules() | refresh_rules() | rules_from(HANDOVER, HANDOVER)));
    d.first_reset();
    every_limit("1600", device_limits(1600));
    changed_trfc(100, 200, 100, 1'b0); changed_trfc(100, 200, 99, 1'b1);
    changed_trfc(100, 50, 100, 1'b0); changed_trfc(100, 50, 99, 1'b1);
    every_change();
    older_holds(TRC_REF, 50); older_holds(TRC_REF, 49); older_holds(TRP_REF, 50); older_holds(TRP_REF, 49);
    older_holds(TRP_MRS, 50); older_holds(TRP_MRS, 49); older_holds(TRTW, 50); older_holds(TRTW, 49);
    nothing_to_close();
    for (int k = 0; k < 8; k++) in_phase_0(k[0], k[1], k[2] ? 12 : 8);
    d.period = 833;
    every_limit("2400", device_limits(2400));
    for (int k = 0; k < random; k++) every_limit($sformatf("random_%0d", k), random_limits());
    d.finish();
  end
endmodule
