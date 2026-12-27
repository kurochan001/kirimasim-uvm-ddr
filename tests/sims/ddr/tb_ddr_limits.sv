// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Every smallest distance of section 5.7, at the PHY interface and at the pins: at the limit, where nothing may be
// reported, and one clock below, where exactly the rule of this limit may be. The first command of the pair stands in each
// phase. The limit is that of DDR4-1600, of DDR4-2400 and of random settings inside section 4.3, and all other limits are as small
// as they can be (1), or as large as they can be where they belong to the other group.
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
      TRP, TRP_REF: o.trp = l.trp;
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
      TRP, TRP_REF: return l.trp;     TCCD_L_RD, TCCD_L_WR: return l.tccd_l;
      TCCD_S_RD, TCCD_S_WR: return 4; TRTW: return l.trtw;            TRTP: return l.trtp;
      TWTR_L: return l.cwl + 4 + l.twtr_l;  TWTR_S: return l.cwl + 4 + l.twtr_s;  TWR: return l.cwl + 4 + l.twr;
      TRFC: return l.trfc;            default: return 0;
    endcase
  endfunction

  function automatic int variants(rule_e r);
    case (r)
      TRCD, TRAS, TRC, TRP, TRP_REF, TCCD_L_RD, TCCD_L_WR, TRTW, TWTR_L, TRTP, TWR: return 2;
      TRC_REF, TFAW: return 3;
      TRFC: return 5;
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

  // After a REFRESH the TRFC of its time holds, whatever the register has later (5.7)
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
    d.rules_on(~(start_rules() | refresh_rules()));
    d.first_reset();
    every_limit("1600", device_limits(1600));
    changed_trfc(100, 200, 100, 1'b0); changed_trfc(100, 200, 99, 1'b1);
    changed_trfc(100, 50, 100, 1'b0); changed_trfc(100, 50, 99, 1'b1);
    d.period = 833;
    every_limit("2400", device_limits(2400));
    for (int k = 0; k < random; k++) every_limit($sformatf("random_%0d", k), random_limits());
    d.finish();
  end
endmodule
