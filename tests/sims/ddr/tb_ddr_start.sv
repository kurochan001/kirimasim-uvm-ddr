// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The start of the DRAM (section 5.3, items INIT-01, INIT-03 and INIT-04), at the PHY interface and at the pins. A start with
// every wait as short as it may be is right. Then each part has one fault, and the checkers name it and nothing else.
// The two long waits last 1 us each. With +FULL=1600 or +FULL=2400 the bench does one start with their full length instead.
module tb;
  timeunit 1ns; timeprecision 1ps;
  import ddr_pkg::*;
  import ddr_rules_pkg::*;
  import slot_driver_pkg::*;
  slot_driver d ();

  // The first commands after a start: a row, a READ, and the row is closed again
  task use_it();
    d.cmd(ACTIVATE, 5, 16'h1234);
    d.idle(40); d.cmd(READ, 5, 8); d.idle(60); d.cmd(PRECHARGE_ALL);
  endtask

  task automatic good(string name, start_t k);
    d.begin_part(name, 1'b0);
    d.start(k);
    use_it();
    d.end_part();
    d.align(); d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4);
  endtask

  // The same with a report of one rule
  task automatic bad(string name, rule_e r, start_t k, int phy = 1, int at_pins = 1);
    d.want(r, phy, at_pins);
    good(name, k);
  endtask

  function automatic bit too_short(longint clocks, longint ps);
    return clocks * d.period < ps;
  endfunction

  // The PHY interface sees RESET_n and CKE once in a cycle
  function automatic longint in_cycles(longint slots);
    return (slots + 3) / 4 * 4;
  endfunction

  task automatic the_long_waits(string name);
    start_t k;
    automatic longint low = d.shortest().reset_low, high = d.shortest().cke_low;
    // At the pins RESET_n rises in each phase, up to four clocks too early
    for (int n = 0; n <= 4; n++) begin
      k = d.shortest(); k.reset_low = low - n; k.cke_low = high + 8; k.txpr += 4;  // the PHY interface sees CKE later
      d.want(RESET_LOW, int'(too_short(in_cycles(low - n), d.phy_cfg.reset_low_ps)), int'(n > 0));
      if (n == 0) d.want_exact(RESET_LOW);
      good($sformatf("%s_reset_low_%0d_short", name, n), k);
    end
    for (int n = 0; n <= 4; n++) begin
      k = d.shortest(); k.reset_low = in_cycles(low); k.cke_low = high - n;
      d.want(CKE_WAIT, int'(too_short(in_cycles(high - n), d.phy_cfg.cke_low_ps)), int'(n > 0));
      if (n == 0) d.want_exact(CKE_WAIT);
      k.txpr += 4;
      good($sformatf("%s_cke_low_%0d_short", name, n), k);
    end
    k = d.shortest(); k.reset_low = in_cycles(low); k.cke_low = in_cycles(high);
    // CK stands still until it has just enough time: 10 ns and 5 clocks
    k.ck_slots = int'(d.slots_for(10_000)); if (k.ck_slots < 5) k.ck_slots = 5;
    d.want_exact(CK_STABLE, 1'b0, 1'b1);
    good($sformatf("%s_ck_stable", name), k);
    k.ck_slots--;
    bad($sformatf("%s_ck_short", name), CK_STABLE, k, 0, 1);
    k.ck_slots = 0;
    bad($sformatf("%s_ck_never", name), CK_STABLE, k, 0, 1);
  endtask

  // Each wait between commands, at its limit and one clock below
  task automatic the_waits(string name);
    start_t k = d.shortest();
    k.reset_low = in_cycles(k.reset_low); k.cke_low = in_cycles(k.cke_low);
    d.want_exact(TXPR); d.want_exact(TMRD); d.want_exact(TMOD);
    good({name, "_shortest"}, k); same_waits(name);
    k.txpr--; bad({name, "_txpr"}, TXPR, k); k.txpr++;
    k.tmrd--; bad({name, "_tmrd"}, TMRD, k, 6, 6); k.tmrd++;
    k.tmod--; bad({name, "_tmod"}, TMOD, k); k.tmod++;
    k.software = 1'b1;
    d.want_exact(TZQINIT); good({name, "_tzqinit_at"}, k);
    k.first--; bad({name, "_tzqinit"}, TZQINIT, k);
  endtask

  task automatic the_dll(string name, int phase);
    limits_t l = d.pin_lim;
    limits_t kept = l;
    start_t k;
    l.tdllk = l.tzqinit + 200 + phase; d.set_limits(l);
    k = d.shortest(); k.reset_low = in_cycles(k.reset_low); k.cke_low = in_cycles(k.cke_low); k.txpr += phase;
    k.software = 1'b1; k.first = l.tdllk - l.tmod;
    d.want_exact(TDLLK); good({name, "_tdllk_at"}, k);
    k.first--; bad({name, "_tdllk"}, TDLLK, k);
    d.set_limits(kept);
  endtask

  task automatic the_faults(string name);
    start_t right = d.shortest();
    start_t k;
    automatic int order[8] = right.order;
    right.reset_low = in_cycles(right.reset_low); right.cke_low = in_cycles(right.cke_low);
    for (int i = 0; i < 7; i++) begin
      k = right; k.order[i] = -1; bad($sformatf("%s_without_mr%0d", name, order[i]), START_ORDER, k);
      k = right; k.mode[i] ^= 14'(1 << $urandom_range(13)); bad($sformatf("%s_wrong_mr%0d", name, i), MODE_VALUE, k);
    end
    for (int i = 0; i < 6; i++) begin k = right; k.order[i] = order[i+1]; k.order[i+1] = order[i]; bad($sformatf("%s_swapped_%0d", name, i), START_ORDER, k); end
    k = right; k.order[7] = -1; bad({name, "_without_zqcl"}, START_ORDER, k);
    k = right; k.order[0] = 3; k.order[1] = 3; bad({name, "_mr3_twice"}, START_ORDER, k);  // the second MR3 is allowed, but MR6 is missing
    k = right; k.bad_zq = 1'b1; bad({name, "_zq_short"}, CODE, k);
    k = right; k.command_at = 0; bad({name, "_command_with_cke"}, CKE_DES, k);
    k = right; k.command_at = -1; bad({name, "_command_before_cke"}, CMD_CKE, k);
    k = right; k.drop_cke = 100; bad({name, "_cke_falls"}, CKE_DROP, k);
    k = right; k.enable_early = 1; bad({name, "_enabled_early"}, ENABLE_EARLY, k, 1, 0);
    // The other CL in MR0, as a driver with the wrong table would have it
    k = right; k.mode[0] = d.pin_cfg.mode[0] == 14'h0310 ? 14'h0964 : 14'h0310; bad({name, "_wrong_cl"}, MODE_VALUE, k);
  endtask

  // Before ZQCL software may write a mode register again. The waits hold after this write too, and the last value holds
  task automatic written_again(string name);
    limits_t kept = d.pin_lim, l = d.pin_lim;
    start_t  right = d.shortest();
    start_t  k;
    right.reset_low = in_cycles(right.reset_low); right.cke_low = in_cycles(right.cke_low);
    for (int m = 0; m < 7; m++) begin
      k = right; k.again_after = 6; k.again = m; k.again_mode = k.mode[m];
      d.want_exact(TMRD); d.want_exact(TMOD); good($sformatf("%s_mr%0d_again", name, m), k);
      k.mode[m] ^= 14'h0008; good($sformatf("%s_mr%0d_corrected", name, m), k);
      k = right; k.again_after = 6; k.again = m; k.again_mode = k.mode[m] ^ 14'h0008; bad($sformatf("%s_mr%0d_spoilt", name, m), MODE_VALUE, k);
    end
    k = right; k.again_after = 2; k.again = 3; k.again_mode = k.mode[3]; good({name, "_again_in_between"}, k);
    k.again_short = 1; bad({name, "_again_tmrd"}, TMRD, k);
    k.again_after = 6; bad({name, "_again_tmrd_last"}, TMRD, k);
    k.again_short = 0; k.tmod--; bad({name, "_again_tmod"}, TMOD, k);
    // MR5 comes before MR6, and once more after it: the first write was too early all the same
    k = right; k.order[1] = 5; k.order[2] = 6; k.again_after = 2; k.again = 5; k.again_mode = k.mode[5]; bad({name, "_early_and_again"}, START_ORDER, k);
    k = right; k.mode[0][8] = 1'b0; bad({name, "_no_dll_reset"}, MODE_VALUE, k);
    // TDLLK counts from the last write to MR0 that resets the DLL. A later one without the reset does not move it
    l.tdllk = l.tzqinit + 300; d.set_limits(l);
    k = right; k.software = 1'b1; k.again_after = 6; k.again = 0; k.again_mode = k.mode[0];
    k.first = l.tdllk - l.tmod; d.want_exact(TDLLK); good({name, "_dll_reset_again_at"}, k);
    k.first--; bad({name, "_dll_reset_again"}, TDLLK, k);
    k.again_mode[8] = 1'b0;
    k.first = l.tdllk - l.tmod - l.tmrd; d.want_exact(TDLLK); good({name, "_dll_kept_at"}, k);
    k.first--; bad({name, "_dll_kept"}, TDLLK, k);
    d.set_limits(kept);
  endtask

  // The PHY gives RESET_n and CKE the delay of the commands (2.4), so both places measure the same waits
  task automatic same_waits(string name);
    if (d.phy_cmds.low_ps != d.pin_cmds.low_ps || d.phy_cmds.high_ps != d.pin_cmds.high_ps)
      $error("WRONG %s: RESET_n and CKE were 0 for %0d and %0d ps at the PHY interface, and %0d and %0d ps at the pins", name,
        d.phy_cmds.low_ps, d.phy_cmds.high_ps, d.pin_cmds.low_ps, d.pin_cmds.high_ps);
  endtask

  // A reset of the block resets the PHY (9.1): what is on its way never comes to the pins, and RESET_n and CKE fall at once
  task automatic block_reset(string name, int late_ps);
    start_t k = d.shortest();
    k.reset_low = in_cycles(k.reset_low); k.cke_low = in_cycles(k.cke_low);
    d.begin_part(name, 1'b0);
    d.start(k);
    d.cmd(ACTIVATE, 5, 16'h1234); d.idle(40); d.align();
    d.cmd(READ, 5, 8); d.idle(23);                          // its line has not come yet
    d.idle(4); force d.pins.cs_n = 1'b1;
    d.cmd(ACTIVATE, 1, 16'h0042); d.cmd(WRITE, 5, 16); d.align();  // the data slots of the WRITE never come
    d.next_rst_n = 1'b0;
    fork begin
      #(late_ps * 1ps);
      force d.pins.reset_n = 1'b0; force d.pins.cke = 1'b0;
      #60;
      d.next_rst_n = 1'b1;
      release d.pins.reset_n; release d.pins.cke; release d.pins.cs_n;
    end join_none
    d.start(k); use_it();
    d.end_part();
    d.align(); d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4);
  endtask

  // Faults that the knobs of a start do not have
  task automatic more_faults();
    start_t k = d.shortest();
    k.reset_low = in_cycles(k.reset_low); k.cke_low = in_cycles(k.cke_low);
    d.want(START_ORDER);                       // the block is enabled and opens a row, and the start has not begun
    d.begin_part("no_start", 1'b0);
    k.order = '{default: -1}; k.tmod = k.txpr;
    d.start(k); use_it();
    d.end_part();
    d.align(); d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4);

    k = d.shortest(); k.reset_low = in_cycles(k.reset_low); k.cke_low = in_cycles(k.cke_low);
    d.want(RESET_LOW); d.want(CMD_CKE, 0, 0);  // CKE is 1 when RESET_n rises
    d.begin_part("cke_in_reset", 1'b0);
    d.align(); d.reset_n = 1'b0; d.cke = 1'b0; d.idle(800); d.cke = 1'b1; d.idle(400); d.reset_n = 1'b1; d.idle(40);
    d.end_part();
    d.want(CMD_CKE, 4, 4);                     // one command in each phase while the DRAM is in reset
    d.begin_part("command_in_reset", 1'b0);
    d.align(); d.reset_n = 1'b0; d.cke = 1'b0; d.idle(40);
    for (int p = 0; p < 4; p++) begin d.cmd(MRS, 3, 0); d.idle(4); end
    d.end_part();
    // CK changes its period, or CK_c does not follow, 8 clocks before CKE rises
    d.want(CK_STABLE, 0, 1);
    d.begin_part("ck_changes", 1'b0);
    d.align(); d.reset_n = 1'b0; d.cke = 1'b0; d.idle(1200); d.reset_n = 1'b1; d.idle(1200); d.cke = 1'b1; d.idle(4); d.period = 1100; d.idle(40);
    d.period = 1250;
    d.end_part();
    d.want(CK_STABLE, 0, 1);
    d.begin_part("ck_c_stands", 1'b0);
    d.align(); d.reset_n = 1'b0; d.cke = 1'b0; d.idle(1200); d.reset_n = 1'b1; d.idle(1200);
    d.cke = 1'b1; force d.pins.ck_c = 1'b0; d.idle(20); release d.pins.ck_c;
    d.end_part();
  endtask

  // Waits after commands of software that end with the change of CTRL.ENABLE (9.2)
  task automatic enable_after(string name, command_e c, int wait_for);
    start_t k = d.shortest();
    k.reset_low = in_cycles(k.reset_low); k.cke_low = in_cycles(k.cke_low);
    for (int short_by = 0; short_by < 2; short_by++) begin
      if (short_by > 0) d.want(ENABLE_EARLY, 1, 0); else if (wait_for % 4 == 0) d.want_exact(ENABLE_EARLY, 1'b1, 1'b0);
      d.begin_part($sformatf("enable_after_%s_%0d_early", name, short_by), 1'b0);
      d.start(k); d.align(); d.next_enable = 1'b0; d.next_busy = 1'b0; d.idle(4);
      d.next_busy = 1'b1; d.idle(4);
      if (c == PRECHARGE_ALL) begin d.cmd(ACTIVATE, 3, 5); d.idle(39); d.cmd(READ, 3, 8); d.idle(63); end  // it counts for open banks alone
      d.cmd(c, 3, int'(d.pin_cfg.mode[3])); d.idle((wait_for + 3) / 4 * 4 - 1 - 4 * short_by);
      d.next_enable = 1'b1; d.next_busy = 1'b0; d.idle(4); d.idle(1200);
      d.end_part();
      d.align(); d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4);
    end
  endtask

  // Of two PRECHARGE commands the older one, with a greater TRP, holds the enable back for longer
  task automatic enable_after_older();
    automatic limits_t kept = d.pin_lim, l = d.pin_lim;
    start_t k = d.shortest();
    k.reset_low = in_cycles(k.reset_low); k.cke_low = in_cycles(k.cke_low);
    for (int short_by = 0; short_by < 2; short_by++) begin
      if (short_by > 0) d.want(ENABLE_EARLY, 1, 0); else d.want_exact(ENABLE_EARLY, 1'b1, 1'b0);
      d.begin_part($sformatf("enable_after_older_%0d_early", short_by), 1'b0);
      d.start(k); d.align(); d.next_enable = 1'b0; d.next_busy = 1'b0; d.idle(4);
      d.next_busy = 1'b1;
      l.trp = 60; d.limits_from_here(l); d.idle(4); d.cmd(PRECHARGE, 3); d.idle(7);
      l.trp = 12; d.limits_from_here(l); d.idle(4); d.cmd(PRECHARGE, 5); d.idle(47 - 4 * short_by);
      d.next_enable = 1'b1; d.next_busy = 1'b0; d.idle(1200);
      d.end_part();
      d.align(); d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4);
      l = kept; d.set_limits(kept);
    end
  endtask

  // The limit before the enable is that of the time of the command too, whatever the registers have at the enable (5.7#23)
  task automatic enable_after_change(command_e c, int old, int next);
    automatic limits_t kept = d.pin_lim, l = d.pin_lim;
    start_t k = d.shortest();
    k.reset_low = in_cycles(k.reset_low); k.cke_low = in_cycles(k.cke_low);
    for (int short_by = 0; short_by < 2; short_by++) begin
      l.trfc = 64; l.trp = 12; d.set_limits(l); d.settle();
      if (short_by > 0) d.want(ENABLE_EARLY, 1, 0); else d.want_exact(ENABLE_EARLY, 1'b1, 1'b0);
      d.begin_part($sformatf("enable_after_%s_%0d_then_%0d_%0d_early", c.name(), old, next, short_by), 1'b0);
      d.start(k); d.align(); d.next_enable = 1'b0; d.next_busy = 1'b0; d.idle(4);
      d.next_busy = 1'b1;
      if (c == REFRESH) l.trfc = old; else l.trp = old;
      d.limits_from_here(l); d.idle(4);
      d.cmd(c, 3); d.idle(7);
      if (c == REFRESH) l.trfc = next; else l.trp = next;
      d.limits_from_here(l); d.idle(old - 8 - 4 * short_by);
      d.next_enable = 1'b1; d.next_busy = 1'b0; d.idle(1200);
      d.end_part();
      d.align(); d.next_enable = 1'b0; d.next_busy = 1'b1; d.idle(4);
    end
    d.set_limits(kept);
  endtask

  initial begin
    automatic int full = 0, random = 6;
    limits_t l;
    start_t k;
    if ($value$plusargs("FULL=%d", full)) begin
      d.set_speed(full); d.set_limits(device_limits(full));
      d.first_reset();
      k = d.shortest(); k.reset_low = in_cycles(k.reset_low); k.cke_low = in_cycles(k.cke_low);
      d.want_exact(CKE_WAIT, 1'b1, 1'b0); d.want_exact(TXPR); d.want_exact(TMRD); d.want_exact(TMOD);  // whole cycles: up to 3 clocks more than the pins need
      good($sformatf("full_%0d", full), k);
      d.finish();
    end
    void'($value$plusargs("RANDOM=%d", random));
    for (int fast = 0; fast < 2; fast++) begin
      automatic int    speed = fast ? 2400 : 1600;
      automatic string name = $sformatf("%0d", speed);
      d.set_speed(speed); d.set_limits(device_limits(speed));
      d.phy_cfg.reset_low_ps = 1_000_000; d.phy_cfg.cke_low_ps = 1_000_000;
      d.pin_cfg.reset_low_ps = 1_000_000; d.pin_cfg.cke_low_ps = 1_000_000;
      if (!fast) begin d.first_reset(); good("first", d.shortest()); end
      the_long_waits(name);
      the_waits(name);
      for (int phase = 0; phase < 4; phase++) the_dll($sformatf("%s_phase_%0d", name, phase), phase);
      the_faults(name);
      written_again(name);
      for (int k = 0; k < 4; k++) block_reset($sformatf("%s_block_reset_%0d", name, k), 100 + 1300 * k);
      if (fast) d.settle();
    end
    d.set_speed(1600); d.set_limits(device_limits(1600));
    d.phy_cfg.reset_low_ps = 1_000_000; d.phy_cfg.cke_low_ps = 1_000_000;
    d.pin_cfg.reset_low_ps = 1_000_000; d.pin_cfg.cke_low_ps = 1_000_000;
    d.settle();
    more_faults();
    l = device_limits(1600); l.trfc = 64; l.trp = 12; l.tmod = 24; d.set_limits(l);
    enable_after("refresh", REFRESH, l.trfc);
    enable_after("precharge", PRECHARGE, l.trp);
    enable_after("precharge_all", PRECHARGE_ALL, l.trp);
    enable_after("mrs", MRS, l.tmod);
    enable_after_change(REFRESH, 200, 100); enable_after_change(REFRESH, 200, 300);
    enable_after_older();
    enable_after_change(PRECHARGE, 40, 20); enable_after_change(PRECHARGE, 40, 60);
    d.phy_cfg.cke_low_ps = 100_000; d.pin_cfg.cke_low_ps = 100_000; d.phy_cfg.reset_low_ps = 100_000; d.pin_cfg.reset_low_ps = 100_000;
    for (int n = 0; n < random; n++) begin     // other waits, so that the commands stand in every phase
      l.txpr = $urandom_range(600, 30); l.tmrd = $urandom_range(20, 4); l.tmod = $urandom_range(60, l.tmrd + 1);
      l.tzqinit = $urandom_range(400, 64); l.tdllk = l.tmod + 1;
      d.set_limits(l);
      the_waits($sformatf("random_%0d", n));
    end
    // A clock so slow that 5 clocks are longer than 10 ns
    d.period = 3000; d.settle();
    the_long_waits("slow");
    d.finish();
  end
endmodule
