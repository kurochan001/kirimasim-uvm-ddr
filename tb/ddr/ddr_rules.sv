// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The checker of the rules of the DRAM, written from the specification alone (docs/notes/d4-rules.md explains it).
//
// One instance stands at the PHY interface, behind dfi_mon, with the limits of the registers. Another one, with AT_PINS at 1,
// stands at the pins, behind pin_mon, with the limits of the device. Both read the same form of slots. cfg.on has a switch for
// each rule. A report starts with the place and the name of the rule, such as phy/TRCD. `log` counts for each rule how often it was
// looked at, how often its limit was met exactly, and how often it was broken.
//
// The limits may change while the block is idle. A distance keeps the limit that `lim` had when its first command came (5.7), so
// the checker stores each limit with the slot of this command.
module ddr_rules
  import ddr_pkg::*, ddr_rules_pkg::*;
#(
  parameter bit AT_PINS = 1'b0
) (
  ddr_cmd_if       in,
  input limits_t   lim,
  input settings_t cfg,
  input logic      enable = 1'b0,  // CTRL.ENABLE and STATUS.BUSY, in the same cycle as the outputs of the block.
  input logic      busy = 1'b0,    // The rules at the pins do not use them
  input logic [2:0] postpone = 3'd7  // REFRESH.POSTPONE. Without it only a debt of 8 is urgent
);
  timeunit 1ns; timeprecision 1ps;

  localparam longint NEVER = -1;
  localparam string  PLACE = AT_PINS ? "pins" : "phy", WHERE = AT_PINS ? "at the pins" : "at the PHY interface";
  localparam int     DLL_RESET = 8;               // the bit of MR0: the only one that is 1 in both values of section 5.3
  // A REFRESH stands in one of the 40 cycles after an edge (5.8#8), and the traffic stops in the third one (5.8#7). The first cycle
  // after an edge begins with it (7.2#1), and both constants count from this cycle. The command counts, not the unit that is retired
  // up to 3 cycles before it
  localparam int     DEADLINE = 39, STOP = 2;
  localparam int     EARLY = 3;                   // cycles from the retirement of a unit to its REFRESH, at most (5.8#2)
  localparam int     ALL = 8, KEPT = 6;           // the ninth history is that of all commands. Each has the last six

  rule_log log = new;

  slot_t  s;                                      // the slot that is looked at
  longint now, at, step_ps = 0, before_ps = NEVER;  // its number, its time, and the time since the one before

  // Reports --------------------------------------------------------------------------------------------

  command_e past[9][KEPT];
  longint   past_slot[9][KEPT];
  int       past_n[9];

  function automatic string history(int b);
    history = "";
    for (int k = past_n[b] > KEPT ? past_n[b] - KEPT : 0; k < past_n[b]; k++)
      history = $sformatf("%s %s in %0d", history, past[b][k % KEPT].name(), past_slot[b][k % KEPT]);
  endfunction

  function automatic void remember(int b);
    past[b][past_n[b] % KEPT] = s.cmd;
    past_slot[b][past_n[b] % KEPT] = now;
    past_n[b]++;
  endfunction

  function automatic string named();
    case (s.cmd)
      ACTIVATE:    return $sformatf("ACTIVATE of row 0x%h in bank %0d", s.row, s.bank);
      READ, WRITE: return $sformatf("%s of column 0x%h in bank %0d", s.cmd.name(), s.col, s.bank);
      PRECHARGE:   return $sformatf("PRECHARGE of bank %0d", s.bank);
      MRS:         return $sformatf("MRS of MR%0d with 0x%h", s.bank, s.mode);
      default:     return s.cmd.name();
    endcase
  endfunction

  function automatic void report(rule_e r, string text, int b = ALL);
    automatic string h = history(b);
    if (!cfg.on[r]) return;
    log.broken[r]++;
    log.last = {r.name(), ": ", text};
    if (h != "") h = {b == ALL ? "; the last commands:" : $sformatf("; the last commands of bank %0d:", b), h};
    $error("%s/%s: %s, slot %0d %s%s", PLACE, r.name(), text, now, WHERE, h);
  endfunction

  function automatic void look(rule_e r, bit exact = 1'b0, int times = 1);
    if (!cfg.on[r]) return;
    log.used[r] += times;
    if (exact) log.exact[r]++;
  endfunction

  // The commands from which a distance counts -----------------------------------------------------------

  typedef struct {
    longint at;                                   // the slot of the first command, or NEVER
    int     limit;                                // the limit that the registers had at this time
  } from_t;
  from_t held[RULES][8];                          // for each rule, and for each bank of the first command (0 where it has none)
  from_t last_acts[4];                            // last_acts[3] is the fourth ACTIVATE before the next one

  function automatic int value_of(rule_e r);      // the table of section 5.7, and the waits of section 5.3
    case (r)
      TRCD: return lim.trcd;            TRAS: return lim.tras;            TRC, TRC_REF: return lim.trc;
      TRRD_L: return lim.trrd_l;        TRRD_S: return lim.trrd_s;        TFAW: return lim.tfaw;
      TRP, TRP_REF, TRP_MRS, ENABLE_EARLY: return lim.trp;                // ENABLE_EARLY: from a PRECHARGE of software
      TCCD_L_RD, TCCD_L_WR: return lim.tccd_l;                            TCCD_S_RD, TCCD_S_WR: return 4;
      TRTW: return lim.trtw;            TWTR_L: return lim.cwl + 4 + lim.twtr_l;
      TWTR_S: return lim.cwl + 4 + lim.twtr_s;                            TRTP: return lim.trtp;
      TWR: return lim.cwl + 4 + lim.twr;                                  TRFC: return lim.trfc;
      TXPR: return lim.txpr;            TMRD: return lim.tmrd;            TMOD: return lim.tmod;
      TZQINIT: return lim.tzqinit;      TDLLK: return lim.tdllk;
      default: return 0;
    endcase
  endfunction

  // The one of two first commands whose distance ends later. With other limits meanwhile it can be the older one
  function automatic from_t longer(from_t x, from_t y);
    if (x.at == NEVER) return y;
    if (y.at == NEVER || x.at + x.limit > y.at + y.limit) return x;
    return x.at + x.limit == y.at + y.limit && x.at > y.at ? x : y;
  endfunction

  function automatic from_t from_now(rule_e r);
    from_now.at = now; from_now.limit = value_of(r);
  endfunction

  function automatic void hold(rule_e r, int b = 0);
    held[r][b] = longer(held[r][b], from_now(r));
  endfunction

  function automatic void drop(rule_e r, int b = 0);
    held[r][b].at = NEVER;
  endfunction

  // The checks of a limit --------------------------------------------------------------------------------

  // A smallest distance in slots, from an earlier command to the one of this slot
  function automatic void distance(rule_e r, from_t from, string first, int b = ALL);
    automatic longint d = now - from.at;
    automatic int     limit = from.limit;
    if (from.at == NEVER) return;
    look(r, d == limit);
    if (d < limit) report(r, $sformatf("%s comes %0d clocks after %s of slot %0d, the limit is %0d", named(), d, first, from.at, limit), b);
  endfunction

  // The same from the commands to several banks, one bit for each: the one that holds for the longest time counts
  function automatic void minimum(rule_e r, bit [7:0] banks, string first, int b = ALL);
    automatic from_t from;
    from.at = NEVER; from.limit = 0;
    for (int k = 0; k < 8; k++) if (banks[k]) from = longer(from, held[r][k]);
    distance(r, from, first, b);
  endfunction

  // A smallest time in ps. It is met exactly when one sample less would break it
  function automatic void at_least(rule_e r, longint have, longint need, string text);
    look(r, have >= need && have - need < step_ps);
    if (have < need) report(r, $sformatf("%s for %0d ps, the limit is %0d ps", text, have, need));
  endfunction

  // State ----------------------------------------------------------------------------------------------

  // All banks, by bank group and bank address. A slot number, or NEVER since the reset of the DRAM
  bit       for_refresh = 1'b0;                   // a PRECHARGE came that can only be for a REFRESH, and this has not come
  bit [7:0] open = '0, touched = '0, vain = '0;   // open; a READ or WRITE since the ACTIVATE; closed without one
  longint   act_ps[8];

  int       pin_looks = 0;                        // slots in which PIN_X, and ODT at the pins, were looked at
  bit       clean = 1'b0;                          // nothing has happened since the last forget()
  bit       was_reset_n = 1'b0, was_cke = 1'b0, was_x = 1'b0, was_odt = 1'b0;
  int       step = 0;                             // the next command of the start. 8 is its end
  logic [13:0] written[7];                        // the last value of each mode register, and when it came
  longint   written_at[7];
  bit [6:0] to_judge = '0;                        // those that were written since the last other command
  bit       dll_reset = 1'b0;                     // a write to MR0 has reset the DLL
  bit [7:0] missed = '0;                          // those that have been reported as missing

  bit       was_enabled = 1'b0, draining = 1'b0, running = 1'b0, fits = 1'b0;
  longint   cycle = 0, next_tick = NEVER, tick_at = NEVER, gap_from = NEVER;
  int       owed = 0, owed_sure = 0;              // refreshes that may be due, and those that must be
  bit       gap_told = 1'b0, debt_told = 1'b0, idle_told = 1'b0, urgent_told = 1'b0;
  longint   owed_since = NEVER, urgent_since = NEVER;  // the cycles in which the debt became 1, and greater than POSTPONE
  longint   quiet_since = NEVER;                  // the cycle from which on the enabled block has had no request and no burst

  bit [63:0] want_wr = '0, want_rd = '0;          // bit k: the slot k clocks from now has data
  bit        wr_wrong = 1'b0, rd_wrong = 1'b0;
  longint    lines[$];                            // for each READ without its line: the cycle of its last data slot
  int        lines_lost = 0;

  bit       kept = 1'b0, dev_gap_told = 1'b0, dev_told = 1'b0;  // kept: the DRAM has something to keep
  bit [7:0] row_told = '0;
  longint   dev_tick = 0, dev_ref = 0, row_due = NEVER, ref_ps[16];
  int       dev_owed = 0, ref_n = 0;

  function automatic void forget();  // the reset of the DRAM
    open = '0; touched = '0; vain = '0; for_refresh = 1'b0;
    foreach (held[r, b]) held[r][b].at = NEVER;
    foreach (last_acts[k]) last_acts[k].at = NEVER;
    foreach (past_n[b]) past_n[b] = 0;
    step = 0; missed = '0; to_judge = '0; dll_reset = 1'b0;
    draining = 1'b0; owed = 0; owed_sure = 0; hasty.delete();
    want_wr = '0; want_rd = '0; lines.delete(); lines_lost = 0;
    kept = 1'b0; row_due = NEVER; row_told = '0; ref_n = 0;
  endfunction

  initial forget();

  // The start (5.3) --------------------------------------------------------------------------------------

  // MR3, MR6, MR5, MR4, MR2, MR1 and MR0 have the places 0 to 6, ZQCL 7, and every other command 8
  function automatic int place_of(slot_t c);
    if (c.cmd == MRS) case (c.bank)
      3'd3: return 0; 3'd6: return 1; 3'd5: return 2; 3'd4: return 3; 3'd2: return 4; 3'd1: return 5; 3'd0: return 6; default: return 8;
    endcase
    if (c.cmd == ZQCL || (c.cmd == NONE && c.act_n === 1'b1 && c.a[16:14] === 3'd6)) return 7;  // also a ZQCL whose A10 is wrong
    return 8;
  endfunction

  function automatic string step_name(int k);
    case (k)
      0: return "MRS of MR3"; 1: return "MRS of MR6"; 2: return "MRS of MR5"; 3: return "MRS of MR4";
      4: return "MRS of MR2"; 5: return "MRS of MR1"; 6: return "MRS of MR0"; default: return "ZQCL";
    endcase
  endfunction

  function automatic void start_step(int place, string what);
    if (step == 8 && !(place < 8 && missed[place])) return;
    look(START_ORDER);
    if (place == step) step++;
    else if (place > step) begin
      report(START_ORDER, $sformatf("%s comes where the start needs %s", what, step_name(step)));
      for (int k = step; k < place; k++) missed[k] = 1'b1;
      step = place < 8 ? place + 1 : 8;
    end else missed[place] = 1'b0;           // out of its order, which has been reported, or a repeated write, which is allowed
  endfunction

  // Software may write a register again, and the last value holds. So the values are judged when the writes have ended: at the
  // next other command, or when the block is enabled. A later write to MR0 need not reset the DLL again
  function automatic void modes_hold();
    automatic logic [13:0] value;
    for (int m = 0; m < 7; m++) if (to_judge[m] && cfg.mode_on[m]) begin
      value = written[m];
      if (m == 0 && dll_reset) value[DLL_RESET] = cfg.mode[0][DLL_RESET];
      look(MODE_VALUE);
      if (value !== cfg.mode[m])
        report(MODE_VALUE, $sformatf("MR%0d has 0x%h since slot %0d, and the settings have 0x%h", m, written[m], written_at[m], cfg.mode[m]));
    end
    to_judge = '0;
  endfunction

  function automatic void start_pins();
    if (s.reset_n === 1'b1 && !was_reset_n) at_least(RESET_LOW, in.low_ps, cfg.reset_low_ps, "RESET_n rises after it and CKE were 0");
    if (s.cke === 1'b1 && !was_cke && s.reset_n === 1'b1) begin
      at_least(CKE_WAIT, in.high_ps, cfg.cke_low_ps, "CKE rises after RESET_n was 1");
      look(CK_STABLE, in.ck_ps >= 10_000 && in.ck_clocks >= 5 && (in.ck_ps - step_ps < 10_000 || in.ck_clocks == 5));
      if (in.ck_ps < 10_000 || in.ck_clocks < 5)
        report(CK_STABLE, $sformatf("CKE rises after CK was regular for %0d ps and %0d clocks, the limits are 10000 ps and 5 clocks", in.ck_ps, in.ck_clocks));
      look(CKE_DES);
      if (s.cs_n === 1'b0) report(CKE_DES, "a command stands in the slot in which CKE rises");
      hold(TXPR);
    end
    if (was_cke && was_reset_n) begin
      if (s.cke === 1'b0) begin
        look(CKE_DROP);
        if (s.reset_n === 1'b1) report(CKE_DROP, "CKE falls, and the DRAM is not in reset");
      end
    end
  endfunction

  // The banks and the limits between commands (5.6, 5.7) ----------------------------------------------------

  function automatic void rows_in_vain(string why);
    for (int b = 0; b < 8; b++) if (vain[b]) report(ROW_UNUSED, $sformatf("bank %0d was opened and closed without a READ or WRITE, and %s", b, why), b);
    vain = '0;
  endfunction

  // After a PRECHARGE for a REFRESH this REFRESH is the next command (5.6#9). The commands do not say what a PRECHARGE is for. It is
  // certain for an unused row, which ROW_UNUSED looks at, and for an enabled block that is not busy: no request waits then (5.1#12), so
  // none needs another row of the bank (5.6#4). The next command of the block counts, also after a disable. Software sends its own
  // commands between the two, and they are none of the block
  function automatic void next_is_refresh();
    if (!running) return;
    if (for_refresh && !(s.cmd inside {PRECHARGE, PRECHARGE_ALL})) begin
      look(REF_NEXT);
      if (s.cmd != REFRESH) report(REF_NEXT, $sformatf("%s follows a PRECHARGE of the idle block, not a REFRESH", named()));
      for_refresh = 1'b0;
    end
    if (enable === 1'b1 && busy === 1'b0 && s.cmd inside {PRECHARGE, PRECHARGE_ALL}) for_refresh = 1'b1;
  endfunction

  function automatic void close(int b);
    minimum(TRAS, 8'(1) << b, "the ACTIVATE", b);
    minimum(TRTP, 8'(1) << b, "the READ", b);
    minimum(TWR, 8'(1) << b, "the WRITE", b);
    look(ROW_UNUSED);
    if (!touched[b]) vain[b] = 1'b1;
    if (AT_PINS) begin
      look(DEV_ROW, at - act_ps[b] <= 9 * cfg.trefi_ps && at - act_ps[b] + step_ps > 9 * cfg.trefi_ps);
      row_too_long(b);
    end
    open[b] = 1'b0;
    precharged(b);
  endfunction

  function automatic void precharged(int b);
    hold(TRP, b); hold(TRP_REF, b); hold(TRP_MRS, b);
    if (!running) hold(ENABLE_EARLY);            // it was software
  endfunction

  function automatic void activate(int b);
    automatic bit [7:0] one = 8'(1) << b, group = 8'h0f << (b / 4 * 4);
    look(ACT_OPEN);
    if (open[b]) report(ACT_OPEN, $sformatf("%s, which is open", named()), b);
    minimum(TRC, one, "the ACTIVATE", b);
    minimum(TRP, one, "the PRECHARGE", b);
    minimum(TRRD_L, group & ~one, "an ACTIVATE in the same group");
    minimum(TRRD_S, ~group, "an ACTIVATE in the other group");
    distance(TFAW, last_acts[3], "the fourth ACTIVATE before it");
    for (int k = 3; k > 0; k--) last_acts[k] = last_acts[k-1];
    last_acts[0] = from_now(TFAW);
    // These four belong to one opening of the row, so nothing from the row before is left
    drop(TRCD, b); drop(TRAS, b); drop(TRTP, b); drop(TWR, b);
    hold(TRCD, b); hold(TRAS, b); hold(TRC, b); hold(TRC_REF, b); hold(TRRD_L, b); hold(TRRD_S, b);
    act_ps[b] = at;
    open[b] = 1'b1; touched[b] = 1'b0; row_told[b] = 1'b0;
    if (row_due == NEVER) row_due = at + 9 * cfg.trefi_ps;
    if (!kept) begin kept = 1'b1; dev_tick = at + cfg.trefi_ps; dev_ref = at; dev_owed = 0; dev_gap_told = 1'b0; dev_told = 1'b0; end
  endfunction

  function automatic void column(int b, bit write);
    automatic bit [7:0] one = 8'(1) << b, group = 8'h0f << (b / 4 * 4);
    look(RW_CLOSED);
    if (!open[b]) report(RW_CLOSED, $sformatf("%s, which is closed", named()), b);
    else minimum(TRCD, one, "the ACTIVATE", b);
    touched[b] = 1'b1;
    if (write) begin
      minimum(TCCD_L_WR, group, "a WRITE in the same group");
      minimum(TCCD_S_WR, ~group, "a WRITE in the other group");
      minimum(TRTW, 8'hff, "a READ");
      hold(TCCD_L_WR, b); hold(TCCD_S_WR, b); hold(TWTR_L, b); hold(TWTR_S, b); hold(TWR, b);
      want_wr |= 64'hf << lim.cwl;
    end else begin
      minimum(TCCD_L_RD, group, "a READ in the same group");
      minimum(TCCD_S_RD, ~group, "a READ in the other group");
      minimum(TWTR_L, group, "a WRITE in the same group");
      minimum(TWTR_S, ~group, "a WRITE in the other group");
      hold(TCCD_L_RD, b); hold(TCCD_S_RD, b); hold(TRTW, b); hold(TRTP, b);
      want_rd |= 64'hf << lim.cl;
      if (!AT_PINS) lines.push_back((now + lim.cl + 3) / 4);   // whatever rule of the lines is on: each needs the others' count
    end
  endfunction

  function automatic void refresh();
    look(REF_OPEN);
    if (open != '0) report(REF_OPEN, $sformatf("REFRESH with the banks %b open", open));
    minimum(TRC_REF, 8'hff, "an ACTIVATE");
    minimum(TRP_REF, 8'hff, "a PRECHARGE");
    if (running) programmed_refresh();           // before hold(): its deadlines count from the REFRESH before
    hold(TRFC);
    if (AT_PINS) device_refresh();
  endfunction

  // Waits that end with the first command that they concern
  function automatic void waits();
    minimum(TRFC, 8'h01, "a REFRESH");
    minimum(TXPR, 8'h01, "the rise of CKE");
    minimum(TZQINIT, 8'h01, "ZQCL");
    drop(TXPR); drop(TZQINIT);
    if (s.cmd == MRS) minimum(TMRD, 8'h01, "an MRS");
    else begin minimum(TMOD, 8'h01, "an MRS"); drop(TMOD); drop(TMRD); end
    if (s.cmd != MRS && s.cmd != ZQCL) begin minimum(TDLLK, 8'h01, "the MRS of MR0 that reset the DLL"); drop(TDLLK); end
    if (s.cmd inside {MRS, ZQCL}) minimum(TRP_MRS, 8'hff, "a PRECHARGE");
  endfunction

  function automatic void code();
    automatic string when_x = " at the end of the cycle, and X or Z before";
    if ((^{s.act_n, s.bank, s.a}) === 1'bx) when_x = "";
    look(CMD_X); look(CODE);
    if (!s.known) report(CMD_X, $sformatf("a command with X or Z: ACT_n %b, bank %b, A %b%s", s.act_n, s.bank, s.a, when_x));
    else case (s.cmd)
      NONE: report(CODE, $sformatf("ACT_n %b, bank %b and A 0x%h are no command", s.act_n, s.bank, s.a));
      ACTIVATE: if ((s.a >> lim.row_bits) != 0)
        report(CODE, $sformatf("%s: A 0x%h has a bit above the %0d bits of the row", named(), s.a, lim.row_bits), int'(s.bank));
      READ, WRITE: if ({s.a[13:10], s.a[2:0]} != 7'b0100_000)
        report(CODE, $sformatf("%s: A is 0x%h, but A12 has to be 1 and A13, A11, A10 and A2 to A0 have to be 0", named(), s.a), int'(s.bank));
      MRS: if (s.bank == 3'd7) report(CODE, "MRS of a mode register 7, which does not exist");
      default: ;
    endcase
  endfunction

  function automatic void command();
    automatic int b = int'(s.bank);
    code();
    if (!AT_PINS && enable === 1'b0 && busy === 1'b0) report(IDLE_CMD, $sformatf("%s while the block is disabled and idle", named()));
    else if (!AT_PINS && !running) begin          // a command of software (5.2)
      look(SW_PHASE);
      if (s.slot[1:0] != 2'd0) report(SW_PHASE, $sformatf("%s of software in phase %0d", named(), s.slot[1:0]));
    end
    if (s.cmd == NONE) begin if (place_of(s) == 7) start_step(7, "ZQCL"); return; end
    if ($isunknown(s.bank) && s.cmd inside {ACTIVATE, READ, WRITE, PRECHARGE, MRS}) return;  // reported, and nobody knows which bank
    if (cfg.on[START_ORDER]) start_step(place_of(s), named());
    waits();
    if (s.cmd != MRS) modes_hold();
    if (vain != '0 && !(s.cmd inside {PRECHARGE, PRECHARGE_ALL})) begin
      if (s.cmd == REFRESH) vain = '0; else rows_in_vain($sformatf("%s follows, not a REFRESH", s.cmd.name()));
    end
    if (!AT_PINS) next_is_refresh();
    if (draining && s.cmd inside {ACTIVATE, READ, WRITE}) refresh_ran(now);
    if (running && s.cmd inside {ACTIVATE, READ, WRITE}) urgent_command();
    case (s.cmd)
      ACTIVATE:      activate(b);
      READ:          column(b, 1'b0);
      WRITE:         column(b, 1'b1);
      PRECHARGE:     if (open[b]) close(b); else precharged(b);  // a closed bank counts too, but not for a PRECHARGE of all banks
      PRECHARGE_ALL: for (int k = 0; k < 8; k++) if (open[k]) close(k);
      REFRESH:       refresh();
      MRS: begin
        look(MRS_OPEN);
        if (open != '0) report(MRS_OPEN, $sformatf("%s with the banks %b open", named(), open));
        if (b < 7) begin written[b] = s.mode; written_at[b] = now; to_judge[b] = 1'b1; end
        hold(TMRD); hold(TMOD);
        if (b == 0 && s.mode[DLL_RESET] === 1'b1) begin drop(TDLLK); hold(TDLLK); dll_reset = 1'b1; end
      end
      ZQCL: begin
        look(ZQ_OPEN);
        if (open != '0) report(ZQ_OPEN, $sformatf("ZQCL with the banks %b open", open));
        hold(TZQINIT);
      end
      default: ;
    endcase
    if (s.cmd inside {MRS, ZQCL}) begin
      look(SW_ONLY);
      if (running) report(SW_ONLY, $sformatf("%s while the block is enabled or ends its work", named()));
    end
    remember(ALL);
    if (s.cmd inside {ACTIVATE, READ, WRITE, PRECHARGE}) remember(b);
    else if (s.cmd inside {PRECHARGE_ALL, REFRESH}) for (int k = 0; k < 8; k++) remember(k);
  endfunction

  // The PHY interface, cycle by cycle -------------------------------------------------------------------------

  function automatic void early(rule_e r, string first);
    automatic longint from = held[r][0].at;
    automatic int     limit = held[r][0].limit;
    if (from == NEVER) return;
    if (now - from == limit) look(ENABLE_EARLY, 1'b1);
    if (now - from < limit) report(ENABLE_EARLY, $sformatf("the block is enabled %0d clocks after %s of slot %0d, the limit is %0d", now - from, first, from, limit));
  endfunction

  function automatic void enabled();
    if (cfg.on[START_ORDER]) start_step(8, "the change of CTRL.ENABLE to 1");
    look(ENABLE_EARLY);
    early(TXPR, "the rise of CKE");
    early(TMOD, "an MRS");
    early(TZQINIT, "ZQCL");
    early(TDLLK, "the MRS of MR0 that reset the DLL");
    modes_hold();
    early(TRFC, "a REFRESH");
    early(ENABLE_EARLY, "a PRECHARGE of software");
    // The first interval begins with this cycle, and the debt is 0 (5.1, 5.8)
    owed = 0; owed_sure = 0; next_tick = cycle + lim.trefi; tick_at = NEVER; gap_from = now;
    gap_told = 1'b0; debt_told = 1'b0; idle_told = 1'b0; urgent_told = 1'b0; draining = 1'b0; quiet_since = NEVER;
    unsure.delete(); open_findings.delete();       // what the drain before left open is never known
  endfunction

  // The end of the work (5.1#8): these waits are over before the first cycle in which the block is not busy any more (5.1#13)
  function automatic void handover(rule_e r, string first);
    automatic from_t from;
    from.at = NEVER; from.limit = 0;
    for (int k = 0; k < 8; k++) from = longer(from, held[r][k]);
    if (from.at == NEVER) return;
    look(HANDOVER, now - from.at == from.limit);
    if (now - from.at < from.limit)
      report(HANDOVER, $sformatf("the control goes to software %0d clocks after %s of slot %0d, the limit is %0d", now - from.at, first, from.at, from.limit));
  endfunction

  function automatic void cycle_begin();
    automatic bit on = enable === 1'b1, idle = enable === 1'b0 && busy === 1'b0;
    fits = lim.trfc + 160 < 4 * lim.trefi;   // TRFC / 4 + 40 < TREFI, without the rounding
    // PINS stays as it is while the block is enabled or busy (4.3), so a RESET_n that falls with the enable comes from a reset of the block.
    // Without a start of the DRAM it has been 0 all the time. A reset makes the block idle at once then, and after a disable it is busy for
    // a cycle at least (5.1#13). While it ends its work a reset looks like the end of this work, so nothing is judged there. Nothing stays
    // either way: the DRAM keeps nothing, and the block takes every bank as closed (5.1#1)
    if (idle && (was_enabled || draining) && s.reset_n === 1'b0) begin before_reset(); forget(); end
    if (on && !was_enabled) enabled();
    else if (!on && was_enabled) draining = s.reset_n === 1'b1 || (busy !== 1'b0 && !was_reset_n);
    else if (draining && idle) begin
      draining = 1'b0;
      look(REF_DRAIN);
      if (owed_sure > 0) report(REF_DRAIN, $sformatf("the block has ended its work, and %0d refreshes are still due", owed_sure));
      handover(TRC_REF, "an ACTIVATE"); handover(TRP_REF, "a PRECHARGE"); handover(TRFC, "a REFRESH");
    end
    was_enabled = on;
    running = on || draining;
    if (idle) begin
      look(IDLE_CMD);
      if (vain != '0) rows_in_vain("no REFRESH follows");
    end
    if (running && cycle == next_tick) begin
      // After a disable nobody outside knows whether the debt still grows. A later command may show that it did
      next_tick += lim.trefi; tick_at = cycle;
      owed++;
      if (on) owed_sure++; else unsure.push_back(now);
      if (owed == 1) owed_since = cycle;
      if (owed == int'(postpone) + 1) urgent_since = cycle;
      if (fits) look(REF_DEBT, on && owed_sure == 8);
    end
    if (!on || busy !== 1'b0) begin quiet_since = NEVER; idle_told = 1'b0; end else if (quiet_since == NEVER) quiet_since = cycle;
    if (s.line === 1'b1) line();
    line_missing();
  endfunction

  function automatic void line_missing();
    if (lines.size() > 0 && cycle - lines[0] > 16) begin
      report(LINE_LATE, $sformatf("no line has come in the 16 cycles after cycle %0d, which had the last data slot of a READ", lines[0]));
      void'(lines.pop_front());
      lines_lost++;
    end
  endfunction

  function automatic void line();
    automatic longint d;
    look(LINE_NONE);
    if (lines.size() == 0) begin
      if (lines_lost > 0) lines_lost--;      // a line that came too late, which has been reported
      else report(LINE_NONE, "phy_rddata_valid is 1, and no READ waits for its line");
      return;
    end
    d = cycle - lines[0];
    if (d < 1 && lines_lost > 0) begin lines_lost--; return; end
    void'(lines.pop_front());
    look(LINE_EARLY, d == 1); look(LINE_LATE, d == 16);
    if (d < 1) report(LINE_EARLY, $sformatf("a line comes %0d cycles after the last data slot of its READ, the limit is 1", d));
    if (d > 16) report(LINE_LATE, $sformatf("a line comes %0d cycles after the last data slot of its READ, the limit is 16", d));
  endfunction

  function automatic void data_slots();
    automatic bit wrong;
    if (want_wr == '0 && want_rd == '0 && s.wrdata_en === 1'b0 && s.rddata_en === 1'b0) begin wr_wrong = 1'b0; rd_wrong = 1'b0; return; end
    if (s.wrdata_en === 1'b1 || want_wr[0]) look(WRDATA_EN, s.wrdata_en === want_wr[0]);
    wrong = !$isunknown(s.wrdata_en) && s.wrdata_en != want_wr[0];
    if (wrong && !wr_wrong) report(WRDATA_EN, $sformatf("phy_wrdata_en is %b, and the WRITE commands with CWL %0d need %b", s.wrdata_en, lim.cwl, want_wr[0]));
    wr_wrong = wrong;
    if (s.rddata_en === 1'b1 || want_rd[0]) look(RDDATA_EN, s.rddata_en === want_rd[0]);
    wrong = !$isunknown(s.rddata_en) && s.rddata_en != want_rd[0];
    if (wrong && !rd_wrong) report(RDDATA_EN, $sformatf("phy_rddata_en is %b, and the READ commands with CL %0d need %b", s.rddata_en, lim.cl, want_rd[0]));
    rd_wrong = wrong;
    if (s.wrdata_en === 1'b1) begin
      look(MASK_X);
      if ($isunknown(s.mask)) report(MASK_X, $sformatf("phy_wrdata_mask is %b in a slot with write data", s.mask));
    end
    want_wr >>= 1; want_rd >>= 1;
  endfunction

  // Refresh against the programmed interval (5.8) ---------------------------------------------------------------

  // After a disable the refresh goes on until the last request has been served and the banks are closed (5.1#5, #6), and nobody outside
  // sees when that is. So a limit may have gone by, or the refresh may have ended before. The finding stays open, with the slot in which
  // the refresh must still have run, until a command shows that it did. A REFRESH that comes too late does not take it away
  typedef struct { rule_e rule; string text; longint ran_in; } finding_t;
  finding_t open_findings[$];
  longint   unsure[$];                             // the first slots after the intervals that owed counts and owed_sure does not

  function automatic void found(rule_e r, string text, longint ran_in);
    if (ran_in == NEVER) report(r, text); else open_findings.push_back('{r, text, ran_in});
  endfunction

  // The slot in which the refresh must have run for a debt of n, NEVER when the debt is that large in any case
  function automatic longint needs(int n);
    return owed_sure >= n ? NEVER : unsure[n - owed_sure - 1];
  endfunction

  function automatic void refresh_ran(longint in_slot);
    while (unsure.size() > 0 && unsure[0] <= in_slot) begin void'(unsure.pop_front()); owed_sure++; end
    for (int n = 0; n < open_findings.size(); n++) if (open_findings[n].ran_in <= in_slot) begin
      report(open_findings[n].rule, $sformatf("%s. This %s shows that the refresh went on after the disable", open_findings[n].text, named()));
      open_findings.delete(n); n--;
    end
  endfunction

  // The first cycle of the 40 in which a REFRESH has to come. They begin after TRFC when this comes later than their reason
  function automatic longint wait_from(longint reason);
    automatic longint free = held[TRFC][0].at == NEVER ? 0 : (held[TRFC][0].at + held[TRFC][0].limit + 3) / 4;
    return free > reason ? free : reason;
  endfunction

  function automatic longint idle_from();
    return wait_from(owed_since > quiet_since ? owed_since : quiet_since);
  endfunction

  // A busy block may have requests that wait, which nobody sees here. Without them the 40 cycles count from the first unit of the debt,
  // and with them from the edge at which the debt became greater than POSTPONE
  // Judged at the end of the last cycle in time, with the registers of this cycle. What comes later is too late to excuse it: a request,
  // a disable, or a reset, which also changes POSTPONE
  function automatic void deadlines();
    if (quiet_since != NEVER && owed_sure > 0 && !idle_told && cycle >= idle_from() + DEADLINE) begin
      report(REF_IDLE, $sformatf("no REFRESH for %0d cycles, and a refresh is due while the block is idle", cycle - idle_from() + 1));
      idle_told = 1'b1;
    end
    if (running && owed > int'(postpone) && !urgent_told && cycle >= wait_from(urgent_since) + DEADLINE) begin
      found(REF_URGENT, $sformatf("no REFRESH for %0d cycles, and the refresh is urgent since cycle %0d", cycle - wait_from(urgent_since) + 1, urgent_since),
        needs(int'(postpone) + 1));
      urgent_told = 1'b1;
    end
  endfunction

  // Nothing for a request from the third cycle after the edge at which a refresh becomes urgent on (5.8#7). So a command is wrong when
  // the refresh is urgent in its cycle and in the two before it. A unit may be retired up to EARLY cycles before its REFRESH (5.8#2),
  // and nobody sees this here. A REFRESH that comes soon after the command may therefore show that the debt was small enough in one of
  // the three cycles, and the verdict waits for it
  typedef struct {
    longint in_cycle;
    int     over[STOP + 1];                       // the units above POSTPONE in the cycle of the command, in the one before it, ...
    string  text;
    int     bank;
  } hasty_t;
  hasty_t hasty[$];

  function automatic void urgent_command();
    automatic hasty_t h;
    automatic bit     wrong = 1'b1;
    look(URGENT_CMD, owed_sure > int'(postpone) && cycle == urgent_since + STOP - 1);
    for (int k = 0; k <= STOP; k++) begin         // the last interval may have ended after this cycle, and TREFI is longer than this time
      h.over[k] = owed_sure - int'(tick_at > cycle - k) - int'(postpone);
      if (h.over[k] <= 0) wrong = 1'b0;
    end
    if (!wrong) return;
    h.in_cycle = cycle; h.bank = int'(s.bank);
    h.text = $sformatf("%s in slot %0d, and the refresh is urgent since cycle %0d", named(), now, urgent_since);
    hasty.push_back(h);
  endfunction

  function automatic void excuse();               // a REFRESH has come
    for (int n = hasty.size() - 1; n >= 0; n--) begin
      automatic bit excused = 1'b0;
      for (int k = 0; k <= STOP; k++) if (cycle <= hasty[n].in_cycle - k + EARLY) begin
        hasty[n].over[k]--;
        if (hasty[n].over[k] <= 0) excused = 1'b1;
      end
      if (excused) hasty.delete(n);
    end
  endfunction

  function automatic void judge_hasty();          // at the end of a cycle
    while (hasty.size() > 0 && cycle >= hasty[0].in_cycle + EARLY) begin
      report(URGENT_CMD, hasty[0].text, hasty[0].bank);
      void'(hasty.pop_front());
    end
  endfunction

  // Before the slot that comes next. After a disable the limit holds only when the refresh runs in this slot
  function automatic void gap_due(longint before_slot);
    if (!fits || gap_told || before_slot - gap_from < 36 * longint'(lim.trefi)) return;
    found(REF_GAP, $sformatf("no REFRESH for %0d clocks since slot %0d, 9 intervals are %0d", before_slot - gap_from, gap_from, 36 * lim.trefi),
      draining ? before_slot : NEVER);
    gap_told = 1'b1;
  endfunction

  function automatic void programmed_refresh();
    if (owed_sure == 0 && unsure.size() > 0) refresh_ran(unsure[0]);  // it can only pay for this interval, so the debt grew at its end (5.8#2)
    excuse();
    look(REF_EARLY, owed == 1 && tick_at == cycle);
    if (quiet_since != NEVER && owed_sure > 0) look(REF_IDLE, cycle == idle_from() + DEADLINE);
    if (owed_sure > int'(postpone)) look(REF_URGENT, cycle == wait_from(urgent_since) + DEADLINE);
    idle_told = 1'b0; urgent_told = 1'b0;
    if (owed == 0) report(REF_EARLY, "REFRESH of the block, and none is due"); else owed--;
    if (owed_sure > 0) owed_sure--;
    if (fits) look(REF_GAP, now - gap_from == 36 * longint'(lim.trefi) - 1);
    gap_from = now; gap_told = 1'b0;
  endfunction

  // A unit may be retired up to 3 cycles before its REFRESH, so only 3 cycles after the end of an interval show the debt
  function automatic void debt();
    if (!running || cycle < tick_at + EARLY) return;
    if (owed > 9) owed = 9;                  // the debt stays at 9, and the refresh is lost
    if (owed_sure > 9) owed_sure = 9;
    while (unsure.size() > owed - owed_sure) void'(unsure.pop_back());
    if (owed < 9) debt_told = 1'b0;
    else if (fits && !debt_told) begin found(REF_DEBT, $sformatf("the refresh debt is 9 since cycle %0d", tick_at), needs(9)); debt_told = 1'b1; end
  endfunction

  // Refresh against the limits of the device (5.8), whoever sends the commands --------------------------------------

  function automatic void device_refresh();
    automatic longint d;
    if (kept) begin
      d = at - dev_ref;
      look(DEV_GAP, d <= 9 * cfg.trefi_ps && d + step_ps > 9 * cfg.trefi_ps);
      if (d > 9 * cfg.trefi_ps && !dev_gap_told) report(DEV_GAP, $sformatf("REFRESH %0d ps after the one before, the limit is %0d ps", d, 9 * cfg.trefi_ps));
      // An interval that ends with this REFRESH is paid by it, also when no more refreshes ahead of time count
      if (dev_tick == at) begin dev_tick += cfg.trefi_ps; look(DEV_POSTPONED, dev_owed == 8); end
      else if (dev_owed > -cfg.ahead) dev_owed--;
      if (dev_owed <= 8) dev_told = 1'b0;
    end
    dev_ref = at; dev_gap_told = 1'b0;
    if (ref_n >= 16) begin
      d = at - ref_ps[ref_n % 16];
      look(DEV_WINDOW, d >= 2 * cfg.trefi_ps && d - step_ps < 2 * cfg.trefi_ps);
      if (d < 2 * cfg.trefi_ps) report(DEV_WINDOW, $sformatf("17 REFRESH commands in %0d ps, at most 16 may come in %0d ps", d, 2 * cfg.trefi_ps));
    end
    ref_ps[ref_n % 16] = at; ref_n++;
  endfunction

  function automatic void row_too_long(int b);
    if (at - act_ps[b] <= 9 * cfg.trefi_ps || row_told[b]) return;
    report(DEV_ROW, $sformatf("bank %0d is open for %0d ps, the limit is %0d ps", b, at - act_ps[b], 9 * cfg.trefi_ps), b);
    row_told[b] = 1'b1;
  endfunction

  // The intervals that have ended before this time. A REFRESH at the very end of one is in time for it
  function automatic void device_ticks(longint moment);
    if (!kept || dev_tick > moment) return;
    while (dev_tick <= moment) begin dev_tick += cfg.trefi_ps; dev_owed++; look(DEV_POSTPONED, dev_owed == 8); end
    if (dev_owed > 8 && !dev_told) begin report(DEV_POSTPONED, $sformatf("%0d refreshes are postponed, the limit is 8", dev_owed)); dev_told = 1'b1; end
  endfunction

  function automatic void device_time();
    if (!kept) return;
    device_ticks(at);
    device_late();
  endfunction

  function automatic void device_late();
    if (!dev_gap_told && at - dev_ref > 9 * cfg.trefi_ps) begin
      report(DEV_GAP, $sformatf("no REFRESH for %0d ps, the limit is %0d ps", at - dev_ref, 9 * cfg.trefi_ps));
      dev_gap_told = 1'b1;
    end
    if (row_due != NEVER && at > row_due) begin
      row_due = NEVER;
      for (int b = 0; b < 8; b++) if (open[b]) begin
        row_too_long(b);
        if (!row_told[b] && (row_due == NEVER || act_ps[b] + 9 * cfg.trefi_ps < row_due)) row_due = act_ps[b] + 9 * cfg.trefi_ps;
      end
    end
  endfunction

  // A reset of the DRAM ends everything that waits for something. What was late before it is reported all the same. At the pins the
  // reset may come between two slots, or long after the last one, when CK stands still. RESET_n may even fall more than once there, and the
  // first fall is the one that counts
  function automatic void before_reset();
    automatic longint slot_at = at;
    if (!AT_PINS) line_missing();
    else if (kept) begin
      if (s.reset_ps != 0) at = longint'(s.reset_ps);
      device_ticks(at - 1);
      device_late();
      at = slot_at;
    end
  endfunction

  // Every slot ------------------------------------------------------------------------------------------------

  function automatic void moved();
    automatic string what = "the data or the mask of a data slot";
    if (s.moved[MOVED_CODE]) what = "the code of a command";
    if (s.moved[MOVED_SIGNAL]) what = "RESET_n, CKE, CS_n or a data enable";
    report(STABLE, {what, " changed after the middle of the cycle"});
  endfunction

  function automatic void known();
    automatic bit x = (^{s.reset_n, s.cke, s.cs_n, s.odt, s.wrdata_en, s.rddata_en, s.line}) === 1'bx;  // a monitor gives 0 for what it does not see
    pin_looks++;
    if (x && !was_x) report(PIN_X, $sformatf("a control signal is X or Z: RESET_n %b, CKE %b, CS_n %b, %s", s.reset_n, s.cke, s.cs_n,
      AT_PINS ? $sformatf("ODT %b", s.odt) : $sformatf("phy_wrdata_en %b, phy_rddata_en %b, phy_rddata_valid %b", s.wrdata_en, s.rddata_en, s.line)));
    was_x = x;
    if (s.moved != '0) moved();
    if (AT_PINS) begin
      if (s.odt === 1'b1 && !was_odt) report(ODT, "ODT is 1");
      was_odt = s.odt === 1'b1;
    end
  endfunction

  function automatic void slot();
    now = longint'(s.slot); at = longint'(s.at_ps); cycle = now / 4;
    // A reset between two slots, while CK stood still
    if (s.reset_n !== 1'b0 && s.reset_ps != 0 && was_reset_n) begin before_reset(); forget(); was_reset_n = 1'b0; was_cke = 1'b0; end
    if (before_ps != NEVER && at > before_ps) step_ps = at - before_ps;
    before_ps = at;
    known();
    if (s.reset_n === 1'b0) begin if (!clean) begin before_reset(); forget(); end clean = 1'b1; end else clean = 1'b0;
    start_pins();
    if (!AT_PINS && s.slot[1:0] == 2'd0) cycle_begin();
    if (AT_PINS) device_ticks(at - 1);
    if (s.cs_n === 1'b0) begin
      look(PIN_X, 1'b0, pin_looks); look(STABLE, 1'b0, pin_looks); if (AT_PINS) look(ODT, 1'b0, pin_looks);  // counted here, because a slot without a command has to cost little
      pin_looks = 0;
      look(CMD_CKE);
      if (s.reset_n !== 1'b1 || s.cke !== 1'b1) report(CMD_CKE, $sformatf("CS_n is 0 with RESET_n %b and CKE %b", s.reset_n, s.cke));
      // The DRAM hears nothing without CKE, and what stands in the slot in which CKE rises has been reported. But the clauses about what an
      // enabled block sends do not ask for RESET_n and CKE, so its commands count in any case, as the intervals and the data slots do
      if (running || (s.reset_n === 1'b1 && s.cke === 1'b1 && was_cke && was_reset_n)) command();
    end
    if (AT_PINS) device_time();
    else begin
      data_slots();
      if (running) gap_due(now + 1);
      if (s.slot[1:0] == 2'd3) begin debt(); judge_hasty(); deadlines(); end
    end
    was_reset_n = s.reset_n === 1'b1;
    was_cke = s.cke === 1'b1;
  endfunction

  int unsigned seen = 0;
  always begin
    in.next_slot(seen, s);
    slot();
  end
endmodule
