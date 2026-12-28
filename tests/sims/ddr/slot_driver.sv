// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The driver of the benches of ddr_rules. A bench sends one slot after the other, and the driver puts them on the PHY
// interface and, one cycle of clk later, on the pins. A checker stands at each of the two places. The driver plays no PHY: it
// has no data and no delays, and it does whatever the bench says, right or wrong.
//
// A part is a piece of a test with what it must report: want() for each report, begin_part(), slots, end_part().
package slot_driver_pkg;
  // What a start does. Distances are in slots, and a bench changes one of them for each fault
  typedef struct {
    longint      reset_low, cke_low;   // RESET_n at 0, and CKE at 0 after it
    int          ck_slots;             // how many slots CK runs before CKE rises. -1: all the time
    int          txpr, tmrd, tmod, first;  // first: from ZQCL to the first command after the start
    int          order[8];             // the numbers of the mode registers, 7 for ZQCL, -1 for nothing
    logic [13:0] mode[7];
    int          again_after;          // behind this place of the order software writes the register `again` once more. -1: never
    int          again;
    logic [13:0] again_mode;
    int          again_short;          // how many clocks this write comes too early
    bit          bad_zq;               // ZQCL with A10 at 0
    int          command_at;           // a REFRESH this many slots after the rise of CKE, or before it. NOWHERE: none
    int          drop_cke;             // CKE falls for a cycle this many slots after ZQCL. 0: never
    bit          software;             // the first command is one of software. The block is enabled otherwise
    int          enable_early;         // cycles by which CTRL.ENABLE comes before the end of the waits
  } start_t;
  localparam int NOWHERE = 1_000_000;
endpackage

module slot_driver;
  timeunit 1ns; timeprecision 1ps;
  import ddr_pkg::*;
  import ddr_rules_pkg::*;
  import slot_driver_pkg::*;

  int   period = 1250;  // of CK, in ps. clk has four of them
  logic clk = 1'b0, rst_n = 1'b0, enable = 1'b0, busy = 1'b1;
  logic [2:0] postpone = 3'd7;  // the register REFRESH.POSTPONE
  logic       postpone_reset = 1'b0;  // POSTPONE takes its value after a reset together with the signals of the next cycle
  bit   any_phase = 1'b1;       // software sends in every phase, for the limits. A part for SW_PHASE sets it to 0

  dfi_if     dfi (.clk, .rst_n);
  ddr4_if    pins ();
  ddr_cmd_if phy_cmds (), pin_cmds ();
  limits_t   phy_lim, pin_lim;
  settings_t phy_cfg, pin_cfg;

  dfi_mon u_dfi_mon (.dfi(dfi), .out(phy_cmds));
  pin_mon u_pin_mon (.pins(pins), .out(pin_cmds));
  ddr_rules #(.AT_PINS(1'b0)) u_phy (.in(phy_cmds), .lim(phy_lim), .cfg(phy_cfg), .enable(enable), .busy(busy), .postpone(postpone));
  ddr_rules #(.AT_PINS(1'b1)) u_pins (.in(pin_cmds), .lim(pin_lim), .cfg(pin_cfg));

  // One cycle of clk at the pins: the slots that stood at the PHY interface in the cycle before ------------------------

  logic [3:0] pin_reset_n = '0, pin_cke = '0, pin_ck = '1, pin_odt = '0;  // RESET_n, CKE, a running CK and ODT for each slot
  logic       late_pins = 1'b0;                                           // the pins change with the rising edge of CK

  logic [3:0]  q_cs_n = '1, q_act_n, q_bg, q_reset_n = '0, q_cke = '0, q_ck = '1, q_odt = '0;
  logic [7:0]  q_ba;
  logic [67:0] q_a;

  task pins_of(int p);
    pins.reset_n = q_reset_n[p]; pins.cke = q_cke[p]; pins.odt = q_odt[p];
    pins.cs_n = q_cs_n[p]; pins.act_n = q_act_n[p]; pins.bg = q_bg[p]; pins.ba = q_ba[2*p +: 2]; pins.a = q_a[17*p +: 17];
  endtask

  initial begin
    automatic int seconds = 0;
    pins.ck_t = 1'b0; pins.ck_c = 1'b1;             // the values after a reset, so that the first slots are known
    dfi.phy_reset_n = 1'b0; dfi.phy_cke = 1'b0; dfi.phy_cs_n = '1; dfi.phy_wrdata_en = '0; dfi.phy_rddata_en = '0; dfi.phy_rddata_valid = 1'b0;
    if ($value$plusargs("AFTER=%d", seconds)) begin repeat (seconds) #1s; #0.781; end  // the whole test comes that much later
    forever one_cycle();
  end

  task one_cycle();
    automatic int length = period, half = period / 2;
    clk = 1'b1;
    q_cs_n = dfi.phy_cs_n; q_act_n = dfi.phy_act_n; q_bg = dfi.phy_bg; q_ba = dfi.phy_ba; q_a = dfi.phy_a;
    q_reset_n = pin_reset_n; q_cke = pin_cke; q_ck = pin_ck; q_odt = pin_odt;
    for (int p = 0; p < 4; p++) begin
      if (p == 2) clk = 1'b0;
      if (!late_pins) pins_of(p);
      #(half * 1ps);
      if (q_ck[p]) begin pins.ck_t = 1'b1; pins.ck_c = 1'b0; end
      if (late_pins && p < 3) pins_of(p + 1);
      #((length - half) * 1ps);
      pins.ck_t = 1'b0; pins.ck_c = 1'b1;
    end
  endtask

  // The slots of the bench ------------------------------------------------------------------------------------------

  longint      t = 0;                  // the slot that comes next. Its remainder by 4 is its phase
  longint      shown = -4;             // the first slot of the cycle that stands at the PHY interface
  logic [3:0]  cs_n = '1, act_n = '1, bg = '0, wr = '0, rd = '0, st_reset_n = '0, st_cke = '0, st_ck = '1, st_odt = '0;
  logic [7:0]  ba = '0;
  logic [67:0] a = '0;
  logic        reset_n = 1'b0, cke = 1'b0, ck = 1'b1, odt = 1'b0;   // of the next slot. The PHY interface has them of phase 0
  logic        next_enable = 1'b0, next_busy = 1'b1, next_rst_n = 1'b0;
  logic [15:0] mask = '0;
  int          cl = 11, cwl = 9;       // where the driver puts the data slots
  bit [63:0]   due_wr = '0, due_rd = '0;
  logic        flip_wr = 1'b0, flip_rd = 1'b0;  // one slot with the wrong value
  logic        x_wr = 1'b0, x_rd = 1'b0;        // one slot with X
  longint      line_cycles[$];         // the cycles in which a line comes
  int          line_delay = 1;         // from the cycle of the last data slot to that of the line
  logic        x_line = 1'b0;
  bit          quiet_bits = 1'b0;      // unused bits are 0. They are X or random otherwise

  // Limits that change as registers do: from the cycle of the slot that comes next on. The pins are one cycle behind
  limits_t next_lim;
  int      lim_step = 0;

  function automatic void limits_from_here(limits_t l);
    if (t % 4 != 0) $error("WRONG the bench changes the limits inside a cycle");
    next_lim = l; lim_step = 1; cl = l.cl; cwl = l.cwl;
  endfunction

  function automatic logic [20:0] encode(command_e c, int bank, int value);  // section 2.4: ACT_n, BG, BA, A
    logic [16:0] row = 17'(value);
    logic [13:0] col = 14'h1000 | 14'(value);
    logic [2:0]  b = 3'(bank);
    logic [16:0] any = quiet_bits ? '0 : 17'($urandom);
    case (c)
      ACTIVATE:      return {1'b0, b, row};
      READ:          return {1'b1, b, 3'd5, col};
      WRITE:         return {1'b1, b, 3'd4, col};
      PRECHARGE:     return {1'b1, b, 3'd2, any[13:11], 1'b0, any[9:0]};
      PRECHARGE_ALL: return {1'b1, any[16:14], 3'd2, any[13:11], 1'b1, any[9:0]};
      REFRESH:       return {1'b1, any[16:14], 3'd1, any[13:0]};
      MRS:           return {1'b1, b, 3'd0, 14'(value)};
      ZQCL:          return {1'b1, any[16:14], 3'd6, any[13:11], 1'b1, any[9:0]};
      default:       return {1'b1, any[16:14], 3'd7, any[13:0]};
    endcase
  endfunction

  task slot(logic select_n = 1'b1, logic [20:0] code = '0);
    automatic int p = int'(t % 4);
    if (select_n === 1'b1 && !quiet_bits) code = $urandom_range(3) == 0 ? 'x : 21'($urandom);
    cs_n[p] = select_n; {act_n[p], bg[p], ba[2*p +: 2], a[17*p +: 17]} = code;
    wr[p] = x_wr ? 1'bx : due_wr[0] ^ flip_wr; rd[p] = x_rd ? 1'bx : due_rd[0] ^ flip_rd;
    flip_wr = 1'b0; flip_rd = 1'b0; x_wr = 1'b0; x_rd = 1'b0;
    due_wr >>= 1; due_rd >>= 1;
    st_reset_n[p] = reset_n; st_cke[p] = cke; st_ck[p] = ck; st_odt[p] = odt;
    t++;
    if (p == 3) begin
      automatic logic line = 1'b0;
      if (line_cycles.size() > 0 && line_cycles[0] == (t - 1) / 4) begin line = 1'b1; void'(line_cycles.pop_front()); end
      @(posedge clk);
      dfi.phy_cs_n <= cs_n; dfi.phy_act_n <= act_n; dfi.phy_bg <= bg; dfi.phy_ba <= ba; dfi.phy_a <= a;
      dfi.phy_wrdata_en <= wr; dfi.phy_rddata_en <= rd; dfi.phy_wrdata_mask <= mask;
      dfi.phy_rddata_valid <= x_line ? 1'bx : line;
      dfi.phy_reset_n <= st_reset_n[0]; dfi.phy_cke <= st_cke[0];
      pin_reset_n <= st_reset_n; pin_cke <= st_cke; pin_ck <= st_ck; pin_odt <= st_odt;
      if (lim_step == 1) begin phy_lim <= next_lim; lim_step = 2; end
      else if (lim_step == 2) begin pin_lim <= next_lim; lim_step = 0; end
      enable <= next_enable; busy <= next_busy; rst_n <= next_rst_n;
      if (postpone_reset) begin postpone <= 3'd7; postpone_reset = 1'b0; end
      shown = t - 4;
      x_line = 1'b0;
    end
  endtask

  task idle(longint n = 1);
    repeat (n) slot();
  endtask

  task until_slot(longint n);
    if (n < t) $error("WRONG the bench is at slot %0d and wants slot %0d", t, n);
    while (t < n) slot();
  endtask

  task align();  // to phase 0
    // The signals of a whole cycle, such as next_enable, belong to the cycle of the slot that comes next
    while (t % 4 != 0) slot();
  endtask

  // A command with the data slots and the line that belong to it
  task cmd(command_e c, int bank = 0, int value = 0);
    if (c == WRITE) due_wr |= 64'hf << cwl;
    if (c == READ) begin
      automatic longint at = (t + cl + 3) / 4 + line_delay;
      due_rd |= 64'hf << cl;
      if (line_cycles.size() > 0 && line_cycles[$] >= at) at = line_cycles[$] + 1;
      line_cycles.push_back(at);
    end
    slot(1'b0, encode(c, bank, value));
  endtask

  task cmd_at(longint n, command_e c, int bank = 0, int value = 0);
    until_slot(n);
    cmd(c, bank, value);
  endtask

  // Expectations ------------------------------------------------------------------------------------------------------

  localparam string PLACE[2] = '{"phy", "pins"};
  int    wanted[2][RULES], exact_wanted[2][RULES], broken_before[2][RULES], exact_before[2][RULES];
  string part_name = "";
  int    checks = 0, parts = 0;

  function automatic void want(rule_e r, int phy = 1, int at_pins = 1);
    wanted[0][r] += phy; wanted[1][r] += at_pins;
  endfunction

  // The same in the middle of a part, for a bench that decides while it runs. The command that breaks the rule stands in the slot
  // `at`. A line PART has to come after everything that was reported before, and before what the checker says about this slot: in the
  // middle of the cycle that has the slot at the PHY interface. The pins are one cycle behind, so the reports of two cycles that
  // follow each other would mix. may_announce() says whether a slot is far enough from the last one, or in the same cycle
  typedef struct { longint at; rule_e rule; } announced_t;
  announced_t announced[$];
  longint     announced_at = -100;                 // the slot of the last announcement
  int         pieces = 0;

  function automatic bit may_announce(longint at);
    return at / 4 == announced_at / 4 || at / 4 >= announced_at / 4 + 2;
  endfunction

  function automatic void announce(rule_e r, longint at);
    if (!may_announce(at)) $error("WRONG %s: the bench breaks %s in slot %0d, too near to slot %0d", part_name, r.name(), at, announced_at);
    want(r);
    announced.push_back('{at, r}); announced_at = at;
  endfunction

  always @(negedge clk) begin
    automatic string list = "";
    while (announced.size() > 0 && announced[0].at < shown + 4) begin
      list = $sformatf("%s %s/%s %s/%s", list, PLACE[0], announced[0].rule.name(), PLACE[1], announced[0].rule.name());
      void'(announced.pop_front());
    end
    if (list != "") begin pieces++; $display("PART %s_%0d:%s", part_name, pieces, list); end
  end

  function automatic int exact_in_part(int w, int r);
    return (w == 0 ? u_phy.log.exact[r] : u_pins.log.exact[r]) - exact_before[w][r];
  endfunction

  function automatic void want_exact(rule_e r, bit phy = 1'b1, bit at_pins = 1'b1);
    exact_wanted[0][r] = int'(phy); exact_wanted[1][r] = int'(at_pins);
  endfunction

  // The rules that are looked at in the coming parts, among those that belong to each place
  function automatic void rules_on(rules_t set, int speed = 1600);
    settings_t c;
    c = phy_settings(speed); phy_cfg.on = c.on & set;
    if (any_phase) phy_cfg.on[SW_PHASE] = 1'b0;
    c = pin_settings(speed); pin_cfg.on = c.on & set;
  endfunction

  // Until everything that has been sent has passed both checkers
  task settle();
    align();
    idle(20);
  endtask

  // The DRAM is reset for one cycle, so nothing is left of the part before. A bench that tests the start does without
  task begin_part(string name, bit reset = 1'b1);
    automatic string list = "";
    automatic rule_e rule;
    settle();
    if (reset) begin
      reset_n = 1'b0; cke = 1'b0; due_wr = '0; due_rd = '0; line_cycles.delete();
      idle(4);
      reset_n = 1'b1; cke = 1'b1;
      settle();
    end
    nothing_between(name);
    part_name = name;
    for (int w = 0; w < 2; w++) for (int r = 0; r < RULES; r++) begin
      broken_before[w][r] = w == 0 ? u_phy.log.broken[r] : u_pins.log.broken[r];
      exact_before[w][r] = w == 0 ? u_phy.log.exact[r] : u_pins.log.exact[r];
      rule = rule_e'(r);
      repeat (wanted[w][r]) list = {list, " ", PLACE[w], "/", rule.name()};
    end
    $display("PART %s:%s", name, list);
    parts++; pieces = 0;
  endtask

  // A report between two parts belongs to nobody, so no part would complain about it
  task nothing_between(string next);
    automatic rule_e rule;
    for (int w = 0; w < 2; w++) for (int r = 0; r < RULES; r++) begin
      rule = rule_e'(r);
      if ((w == 0 ? u_phy.log.broken[r] : u_pins.log.broken[r]) != broken_before[w][r])
        $error("WRONG before %s: %s reported between two parts %s", next, rule.name(), PLACE[w]);
    end
  endtask

  task end_part();
    automatic rule_e rule;
    automatic int n;
    settle();
    for (int w = 0; w < 2; w++) for (int r = 0; r < RULES; r++) begin
      rule = rule_e'(r);
      n = (w == 0 ? u_phy.log.broken[r] : u_pins.log.broken[r]) - broken_before[w][r];
      if (n != wanted[w][r]) $error("WRONG %s: %s reported %0d times %s, wanted %0d", part_name, rule.name(), n, PLACE[w], wanted[w][r]);
      n = (w == 0 ? u_phy.log.exact[r] : u_pins.log.exact[r]) - exact_before[w][r];
      if (exact_wanted[w][r] > 0 && n == 0) $error("WRONG %s: the limit of %s was not met exactly %s", part_name, rule.name(), PLACE[w]);
      wanted[w][r] = 0; exact_wanted[w][r] = 0;
      broken_before[w][r] = w == 0 ? u_phy.log.broken[r] : u_pins.log.broken[r];
    end
    checks++;
  endtask

  // The last report of each checker names this distance and this limit
  task says(string text);
    if (!has(u_phy.log.last, text)) $error("WRONG %s: the report at the PHY interface does not say '%s': %s", part_name, text, u_phy.log.last);
    if (!has(u_pins.log.last, text)) $error("WRONG %s: the report at the pins does not say '%s': %s", part_name, text, u_pins.log.last);
    checks++;
  endtask

  function automatic bit has(string all, string text);
    for (int k = 0; k + text.len() <= all.len(); k++) if (all.substr(k, k + text.len() - 1) == text) return 1'b1;
    return 1'b0;
  endfunction

  function automatic void set_limits(limits_t l);
    phy_lim = l; pin_lim = l; cl = l.cl; cwl = l.cwl;
  endfunction

  function automatic void set_speed(int speed);  // the settings of a checker, and the clock
    phy_cfg = phy_settings(speed); pin_cfg = pin_settings(speed);
    if (any_phase) phy_cfg.on[SW_PHASE] = 1'b0;
    period = speed == 2400 ? 833 : 1250;
  endfunction

  // The start of the DRAM (5.3) ---------------------------------------------------------------------------------------

  longint cke_slot, zq_slot, mr0_slot, enable_slot;

  function automatic longint slots_for(longint ps);
    return (ps + period - 1) / period;
  endfunction

  // Every wait as short as it may be
  function automatic start_t shortest();
    start_t k;
    k.reset_low = slots_for(pin_cfg.reset_low_ps); k.cke_low = slots_for(pin_cfg.cke_low_ps); k.ck_slots = -1;
    k.txpr = pin_lim.txpr; k.tmrd = pin_lim.tmrd; k.tmod = pin_lim.tmod; k.first = pin_lim.tzqinit;
    k.order = '{3, 6, 5, 4, 2, 1, 0, 7}; k.mode = pin_cfg.mode; k.bad_zq = 1'b0;
    k.again_after = -1; k.again = 0; k.again_mode = '0; k.again_short = 0;
    k.command_at = NOWHERE; k.drop_cke = 0; k.software = 1'b0; k.enable_early = 0;
    return k;
  endfunction

  task start(start_t k);
    automatic longint next;
    automatic int     last = -1;
    align();
    reset_n = 1'b0; cke = 1'b0; due_wr = '0; due_rd = '0; line_cycles.delete(); next_enable = 1'b0; next_busy = 1'b1;
    ck = k.ck_slots < 0;
    idle(k.reset_low);
    reset_n = 1'b1;
    cke_slot = t + k.cke_low;
    if (k.command_at < 0) cmd_at(cke_slot + k.command_at, REFRESH);
    if (k.ck_slots >= 0) begin until_slot(cke_slot - k.ck_slots); ck = 1'b1; end
    until_slot(cke_slot);
    cke = 1'b1;
    if (k.command_at >= 0 && k.command_at != NOWHERE) cmd_at(cke_slot + k.command_at, REFRESH);
    next = cke_slot + k.txpr;
    zq_slot = 0; mr0_slot = 0;
    foreach (k.order[i]) if (k.order[i] >= 0) begin
      if (last >= 0) next = t - 1 + (k.order[i] == 7 ? k.tmod : k.tmrd);
      last = k.order[i];
      if (last == 0 && k.mode[0][8]) mr0_slot = next;   // bit 8 resets the DLL
      if (last < 7) cmd_at(next, MRS, last, int'(k.mode[last]));
      else begin
        until_slot(next);
        zq_slot = next;
        if (k.bad_zq) slot(1'b0, encode(ZQCL, 0, 0) & ~21'h400); else cmd(ZQCL);
      end
      if (i == k.again_after) begin
        next = t - 1 + k.tmrd - k.again_short;
        if (k.again == 0 && k.again_mode[8]) mr0_slot = next;
        cmd_at(next, MRS, k.again, int'(k.again_mode));
      end
    end
    if (k.drop_cke > 0) begin until_slot(zq_slot + k.drop_cke); align(); cke = 1'b0; idle(4); cke = 1'b1; end
    next = last == 7 ? zq_slot + k.first : mr0_slot + pin_lim.tdllk;
    if (next < t) next = t + k.tmod;
    if (k.software) begin cmd_at(next, REFRESH); idle(pin_lim.trfc + 4); align(); next = t; end
    if (last == 7 && !k.software && k.first >= pin_lim.tzqinit && next < mr0_slot + pin_lim.tdllk) next = mr0_slot + pin_lim.tdllk;
    until_slot((next + 3) / 4 * 4 - 4 * k.enable_early);
    next_enable = 1'b1; next_busy = 1'b0; enable_slot = t;
    until_slot(next > t ? next : t);
  endtask

  task first_reset();
    next_rst_n = 1'b0; idle(12);
    next_rst_n = 1'b1; idle(4);
  endtask

  task finish();
    settle();
    nothing_between("the end");
    $display("CHECKS %0d", checks);
    $finish;
  endtask
endmodule
