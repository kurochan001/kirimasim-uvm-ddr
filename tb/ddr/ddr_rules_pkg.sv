// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// What the monitors of the commands and the checker ddr_rules share: the form of a slot, the names of the rules, the
// settings of a checker and its counters. Every number comes from the specification (docs/dut/ddr_mc_spec.docx).
package ddr_rules_pkg;
  timeunit 1ns; timeprecision 1ps;
  import ddr_pkg::*;

  // One DRAM clock as a monitor has seen it. A monitor at the PHY interface and one at the pins give the same form.
  typedef struct packed {
    logic [63:0] slot;       // its number. At the PHY interface the remainder by 4 is the phase
    logic [63:0] at_ps;      // when it was sampled
    logic        reset_n, cke, cs_n, act_n;
    logic [16:0] a;          // the address pins as they were
    logic        known;      // every bit of act_n, the bank and a is 0 or 1, at the PHY interface from the middle of the cycle on
    command_e    cmd;        // DES without a command, NONE for a code that is not in the table of section 2.4
    logic [2:0]  bank;       // bank group and bank address, or the number of the mode register
    logic [15:0] row;        // for ACTIVATE. For READ and WRITE: the row that is open in the bank, X when there is none
    logic [9:0]  col;        // for READ and WRITE
    logic [13:0] mode;       // for MRS: the value
    logic        odt;                          // at the pins only
    logic        wrdata_en, rddata_en, line;   // at the PHY interface only. line: phy_rddata_valid, in phase 0 of its cycle
    logic [3:0]  mask;                         // at the PHY interface only
    logic [2:0]  moved;                        // at the PHY interface only: what changed after the middle of its cycle
    logic [63:0] reset_ps;                     // when RESET_n fell first after the slot before this one, 0 when it did not. ddr_cmd_if fills it in
  } slot_t;

  // The bits of slot_t.moved. A field counts only where section 2.4 gives it a meaning
  localparam int MOVED_SIGNAL = 0, MOVED_CODE = 1, MOVED_DATA = 2;

  // The names stand at the start of the reports. The number behind the name of a section is that of the specification.
  typedef enum int {
    // Codes and pins (2.4, 3, 9.3)
    PIN_X, STABLE, CMD_X, CODE, ODT,
    // Start (5.3)
    RESET_LOW, CKE_WAIT, CK_STABLE, CKE_DES, CKE_DROP, CMD_CKE, START_ORDER, MODE_VALUE, TXPR, TMRD, TMOD, TZQINIT, TDLLK, ENABLE_EARLY,
    // State of the banks (5.6, 5.8)
    ACT_OPEN, RW_CLOSED, REF_OPEN, MRS_OPEN, ZQ_OPEN, ROW_UNUSED, REF_NEXT,
    // The table of section 5.7. TRC_REF and TRP_REF are the paths to a REFRESH, TRP_MRS that to MRS and ZQCL, _RD and _WR the two rows for columns
    TRCD, TRAS, TRC, TRC_REF, TRRD_L, TRRD_S, TFAW, TRP, TRP_REF, TRP_MRS, TCCD_L_RD, TCCD_S_RD, TCCD_L_WR, TCCD_S_WR,
    TRTW, TWTR_L, TWTR_S, TRTP, TWR, TRFC,
    // Data at the PHY interface (2.4, 9.3)
    WRDATA_EN, RDDATA_EN, MASK_X, LINE_EARLY, LINE_LATE, LINE_NONE,
    // Who sends, and when the control goes to software (2.4, 5.1, 5.2)
    IDLE_CMD, SW_ONLY, SW_PHASE, HANDOVER,
    // Refresh against the programmed interval (5.1, 5.8)
    REF_EARLY, REF_DEBT, REF_GAP, REF_DRAIN, REF_IDLE, REF_URGENT, URGENT_CMD,
    // Refresh against the limits of the device (5.8)
    DEV_POSTPONED, DEV_GAP, DEV_WINDOW, DEV_ROW,
    RULES
  } rule_e;

  typedef bit [RULES-1:0] rules_t;  // one switch for each rule

  function automatic rules_t rules_from(rule_e first, rule_e last);
    rules_t set = '0;
    for (int r = int'(first); r <= int'(last); r++) set[r] = 1'b1;
    return set;
  endfunction

  // Groups, to switch off parts of the checker in a synthetic test
  function automatic rules_t start_rules();   return rules_from(RESET_LOW, ENABLE_EARLY); endfunction
  function automatic rules_t limit_rules();   return rules_from(TRCD, TRFC); endfunction
  function automatic rules_t refresh_rules(); return rules_from(REF_EARLY, DEV_ROW); endfunction

  typedef struct {
    rules_t      on;
    longint      reset_low_ps, cke_low_ps;  // the two long waits of the start. A test may make them shorter
    longint      trefi_ps;                  // the interval of the device, whatever the register REFRESH has
    int          ahead;                     // how many refreshes sent before they are due count for later ones
    logic [13:0] mode[7];                   // the values of MR0 to MR6
    bit [6:0]    mode_on;                   // which of them are compared
  } settings_t;

  // The counters of one checker. It is a class, so that a module and a UVM component can both hold it.
  class rule_log;
    int    used[RULES];    // how often the rule was looked at
    int    exact[RULES];   // how often a limit was met exactly. For a time in ps: within one sample of the limit
    int    broken[RULES];  // how often it was reported
    string last = "";      // the last report

    function int reports();
      reports = 0;
      foreach (broken[r]) reports += broken[r];
    endfunction

    // The names of the rules of a set whose limit was never met exactly
    function string never_exact(rules_t set);
      rule_e rule;
      never_exact = "";
      foreach (exact[r]) if (set[r] && exact[r] == 0) begin rule = rule_e'(r); never_exact = {never_exact, " ", rule.name()}; end
    endfunction
  endclass

  // Section 2.4 -----------------------------------------------------------------------------------------

  // The fields of a slot that follow from its code. `live` is 0 when nobody listens, such as a DRAM with CKE at 0.
  function automatic slot_t decode(logic live, logic cs_n, logic act_n, logic bg, logic [1:0] ba, logic [16:0] a);
    slot_t s = '0;
    s.cs_n = cs_n;
    s.cmd = DES;
    if (cs_n === 1'b1) return s;   // the other signals of such a slot mean nothing (section 2.4)
    s.act_n = act_n; s.a = a; s.bank = {bg, ba};
    s.known = (^{act_n, bg, ba, a}) !== 1'bx;
    s.row = a[15:0]; s.col = a[9:0]; s.mode = a[13:0];
    if (live === 1'b1 && cs_n === 1'b0) begin
      s.cmd = NONE;
      if (act_n === 1'b0) s.cmd = ACTIVATE;
      else if (act_n === 1'b1)
        case (a[16:14])
          3'd5: s.cmd = READ;
          3'd4: s.cmd = WRITE;
          3'd2: if (a[10] === 1'b1) s.cmd = PRECHARGE_ALL; else if (a[10] === 1'b0) s.cmd = PRECHARGE;
          3'd1: s.cmd = REFRESH;
          3'd0: s.cmd = MRS;
          3'd6: if (a[10] === 1'b1) s.cmd = ZQCL;   // with 0 it is the short calibration, which the block does not use
          default: s.cmd = NONE;
        endcase
    end
    return s;
  endfunction

  // Section 5.3 -----------------------------------------------------------------------------------------

  // The limits of the device at DDR4-1600 (speed 1600) or DDR4-2400 (speed 2400)
  function automatic limits_t device_limits(int speed);
    limits_t l;
    bit fast = speed == 2400;
    l.trcd = fast ? 17 : 11; l.trp = fast ? 17 : 11; l.tras = fast ? 39 : 28; l.trtp = fast ? 9 : 6;
    l.trc = fast ? 56 : 39; l.twr = fast ? 18 : 12; l.trfc = fast ? 421 : 280;
    l.trrd_s = fast ? 7 : 5; l.trrd_l = fast ? 8 : 6; l.tfaw = fast ? 36 : 28; l.tccd_l = fast ? 6 : 5;
    l.twtr_s = fast ? 3 : 2; l.twtr_l = fast ? 9 : 6; l.trtw = fast ? 11 : 8;
    l.cl = fast ? 17 : 11; l.cwl = fast ? 12 : 9; l.trefi = fast ? 2340 : 1560; l.row_bits = 16;
    l.txpr = fast ? 433 : 288; l.tmrd = 8; l.tmod = 24; l.tzqinit = 1024; l.tdllk = fast ? 768 : 597;
    return l;
  endfunction

  function automatic settings_t common_settings(int speed);
    settings_t c;
    bit fast = speed == 2400;
    c.on = '0;
    c.reset_low_ps = 64'd200_000_000; c.cke_low_ps = 64'd500_000_000;
    c.trefi_ps = 64'd7_800_000; c.ahead = 8;
    c.mode[0] = fast ? 14'h0964 : 14'h0310; c.mode[1] = 14'h0001; c.mode[2] = fast ? 14'h0018 : 14'h0000; c.mode[3] = 14'h0000;
    c.mode[4] = 14'h0000; c.mode[5] = 14'h0400; c.mode[6] = fast ? 14'h0800 : 14'h0400;
    c.mode_on = '1;
    return c;
  endfunction

  // The settings of the checker at the PHY interface: everything but the clock of the DRAM and the limits of the device
  function automatic settings_t phy_settings(int speed);
    settings_t c = common_settings(speed);
    c.on = '1;
    c.on &= ~rules_from(DEV_POSTPONED, DEV_ROW);
    c.on[ODT] = 1'b0; c.on[CK_STABLE] = 1'b0;
    return c;
  endfunction

  // The settings of the checker at the pins: no data slots, no register, and the limits of the device for the refresh
  function automatic settings_t pin_settings(int speed);
    settings_t c = common_settings(speed);
    c.on = '1;
    c.on &= ~rules_from(WRDATA_EN, URGENT_CMD);
    c.on[ENABLE_EARLY] = 1'b0; c.on[STABLE] = 1'b0; c.on[REF_NEXT] = 1'b0;
    return c;
  endfunction
endpackage
