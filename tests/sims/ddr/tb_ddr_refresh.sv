// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The rules of the refresh (sections 5.1 and 5.8, item REF-07). At the PHY interface they count programmed intervals, at the
// pins the interval of the device. Each largest value is tried at its limit and one clock or one event above, also with a
// REFRESH that never comes. Where two rules would report the same delay, the bench switches one of them off. With +DEADLINES it
// tests the deadlines of a refresh instead, with +FULL the interval of the device at its full length.
module tb;
  timeunit 1ns; timeprecision 1ps;
  import ddr_pkg::*;
  import ddr_rules_pkg::*;
  slot_driver d ();

  longint enabled_at;   // the first slot with CTRL.ENABLE at 1
  int     trefi;        // cycles

  // At the PHY interface --------------------------------------------------------------------------------------

  task automatic enable();
    d.align();
    d.next_enable = 1'b1; d.next_busy = 1'b0;
    enabled_at = d.t;
  endtask

  // The enable goes back to 0. The block says that it is busy until done()
  task automatic disable_block();
    d.align();
    d.next_enable = 1'b0; d.next_busy = 1'b1;
  endtask

  task automatic done();
    d.align();
    d.next_busy = 1'b0; d.idle(8); d.next_busy = 1'b1;
  endtask

  function automatic longint tick(int n);  // the first slot after the end of interval n, 1 for the first one
    return enabled_at + 4 * longint'(trefi) * n;
  endfunction

  task automatic refreshes(int n);
    repeat (n) begin d.cmd(REFRESH); d.idle(d.phy_lim.trfc - 1); end
  endtask

  // End a part without a report about what is still due
  task automatic stop();
    d.end_part();
    d.next_enable = 1'b0; d.next_busy = 1'b1;
  endtask

  // The deadlines have parts of their own, and the others let the refresh wait for as long as the debt allows
  task automatic only(rules_t set);
    d.rules_on(set & ~rules_from(REF_IDLE, URGENT_CMD) | rules_from(TRFC, TRFC) | rules_from(IDLE_CMD, SW_ONLY));
  endtask

  task automatic programmed(string name, int phase);
    only(refresh_rules() & ~rules_from(REF_GAP, REF_GAP));
    // 8 refreshes are due and wait. The REFRESH after the ninth interval may stand up to 3 cycles after its end
    d.want_exact(REF_DEBT, 1'b1, 1'b0);
    d.begin_part({name, "_debt_9_paid_in_time"});
    enable(); d.until_slot(tick(9) + 12 + phase); refreshes(9);
    stop();
    d.want(REF_DEBT, 1, 0);
    d.begin_part({name, "_debt_9_paid_late"});
    enable(); d.until_slot(tick(9) + 16 + phase); refreshes(9);
    stop();
    d.want(REF_DEBT, 1, 0);
    d.begin_part({name, "_debt_never_paid"});
    enable(); d.until_slot(tick(11) + phase);
    stop();
    d.want(REF_DEBT, 2, 0);                       // the debt falls below 9 and comes back
    d.begin_part({name, "_debt_9_twice"});
    enable(); d.until_slot(tick(9) + 40 + phase); refreshes(1); d.until_slot(tick(10) + 40);
    stop();
    only(refresh_rules() & ~rules_from(REF_DEBT, REF_DEBT));
    for (int from = 0; from < 2; from++) begin    // from the enable, and from a REFRESH
      automatic longint first;
      for (int k = 0; k < 3; k++) begin           // the last slot in time, one clock later, never
        if (k == 0) d.want_exact(REF_GAP, 1'b1, 1'b0); else d.want(REF_GAP, 1, 0);
        d.begin_part($sformatf("%s_gap_%0d_%0d", name, from, k));
        enable(); first = enabled_at;
        if (from == 1) begin first = tick(1) + phase; d.cmd_at(first, REFRESH); end
        d.until_slot(first + 36 * trefi - 1 + (k == 1 ? 1 : 0));
        if (k == 2) d.idle(100); else refreshes(2);
        stop();
      end
    end
    only(refresh_rules());
    d.want_exact(REF_EARLY, 1'b1, 1'b0);
    d.begin_part({name, "_refresh_when_due"});
    enable(); for (int n = 1; n < 5; n++) begin d.cmd_at(tick(n) + phase, REFRESH); end
    stop();
    d.want(REF_EARLY, 1, 0);
    d.begin_part({name, "_refresh_before_due"});
    enable(); d.cmd_at(tick(1) + phase, REFRESH); d.cmd_at(tick(2) - 4 + phase, REFRESH);
    stop();
    d.want(REF_EARLY, 1, 0);
    d.begin_part({name, "_one_refresh_too_many"});
    enable(); d.until_slot(tick(3) + phase); refreshes(4);
    stop();
  endtask

  // The end of the work (5.1): one REFRESH for each refresh of the debt
  task automatic drains(int phase);
    only(refresh_rules());
    for (int paid = 2; paid < 5; paid++) begin
      if (paid == 2) d.want(REF_DRAIN, 1, 0);
      if (paid == 4) d.want(REF_EARLY, 1, 0);
      d.begin_part($sformatf("drain_3_paid_%0d_phase_%0d", paid, phase));
      enable(); d.until_slot(tick(3) + 40); disable_block(); d.idle(4 + phase); refreshes(paid);
      done();
      stop();
    end
    // An interval ends after the disable. Without a later ACTIVATE, READ or WRITE both 1 and 2 refreshes are right
    for (int k = 0; k < 4; k++) begin
      if (k == 2) d.want(REF_DRAIN, 1, 0);
      d.begin_part($sformatf("drain_over_an_interval_%0d_phase_%0d", k, phase));
      enable(); d.cmd_at(tick(1) + 10, ACTIVATE, 1, 7); d.until_slot(tick(2) - 40); disable_block(); d.until_slot(tick(2) + 8 + phase);
      if (k > 1) d.cmd(READ, 1, 8); d.idle(40); d.cmd(PRECHARGE, 1); d.idle(40);
      refreshes(k == 0 || k == 2 ? 1 : 2);
      done();
      stop();
    end
    // A new enable begins with a debt of 0 and a new interval, and commands of software in between do not count
    d.begin_part($sformatf("enable_again_phase_%0d", phase));
    enable(); d.until_slot(tick(3) + 40); disable_block(); d.idle(4); refreshes(3); done(); d.idle(phase); refreshes(2);
    enable(); d.cmd_at(tick(1) + phase, REFRESH); d.until_slot(tick(3)); refreshes(2);
    stop();
    d.want(REF_EARLY, 1, 0);
    d.begin_part($sformatf("enable_again_too_early_phase_%0d", phase));
    enable(); d.until_slot(tick(1) + 40); disable_block(); d.idle(4); refreshes(1); done(); d.idle(phase);
    enable(); d.cmd_at(tick(1) - 4 + phase, REFRESH);
    stop();
    // After a disable the gap is still a rule when the block goes on with its work. In time there are 8 refreshes to pay: a ninth REFRESH
    // would show that the refresh ran for 9 intervals without one
    only(refresh_rules() & ~rules_from(REF_DEBT, REF_DEBT));
    for (int late = 0; late < 2; late++) begin
      if (late) d.want(REF_GAP, 1, 0);
      d.begin_part($sformatf("gap_after_disable_%0d_phase_%0d", late, phase));
      enable(); d.cmd_at(tick(1), ACTIVATE, 1, 7); d.until_slot(tick(8)); disable_block();
      d.cmd_at(tick(9) - 1 + late, READ, 1, 8); d.idle(40); d.cmd(PRECHARGE, 1); d.idle(40); refreshes(8 + late);
      stop();
    end
  endtask

  // The deadlines of a refresh (5.8): 40 cycles for a block without requests and for an urgent refresh, and the third cycle for the
  // stop of the traffic. late: 0 is the last cycle in time, 1 the next one, 2 never
  function automatic longint cycle_slot(longint from, int cycles, int phase);
    return (from + 3) / 4 * 4 + 4 * cycles + phase;
  endfunction

  task automatic deadlines(int phase);
    d.rules_on(rules_from(TRFC, TRFC) | rules_from(REF_EARLY, REF_EARLY) | rules_from(REF_IDLE, URGENT_CMD));
    for (int late = 0; late < 3; late++) begin
      if (late) d.want(REF_IDLE, 1, 0); else d.want_exact(REF_IDLE, 1'b1, 1'b0);
      d.begin_part($sformatf("idle_deadline_%0d_phase_%0d", late, phase));
      enable();                                    // from the end of the interval on
      if (late < 2) begin d.cmd_at(tick(1) + 4 * (39 + late) + phase, REFRESH); d.align(); d.next_busy = 1'b1; end else d.until_slot(tick(2) - 8);
      d.next_busy = 1'b1; d.idle(40);
      stop();
      if (late) d.want(REF_IDLE, 1, 0); else d.want_exact(REF_IDLE, 1'b1, 1'b0);
      d.begin_part($sformatf("idle_deadline_after_requests_%0d_phase_%0d", late, phase));
      enable(); d.next_busy = 1'b1; d.until_slot(tick(1) + 4 * 90); d.next_busy = 1'b0;
      if (late < 2) begin d.cmd_at(tick(1) + 4 * (90 + 39 + late) + phase, REFRESH); d.align(); end else d.until_slot(tick(2) - 8);
      d.next_busy = 1'b1; d.idle(40);
      stop();
      if (late) d.want(REF_IDLE, 1, 0); else d.want_exact(REF_IDLE, 1'b1, 1'b0);
      d.begin_part($sformatf("idle_deadline_after_trfc_%0d_phase_%0d", late, phase));
      enable(); d.next_busy = 1'b1; d.until_slot(tick(2) + 12); d.next_busy = 1'b0; d.idle(4 + phase);
      begin
        automatic longint first = d.t;
        d.cmd(REFRESH);
        if (late < 2) d.cmd_at(cycle_slot(first + d.phy_lim.trfc, 39 + late, phase), REFRESH); else d.idle(400);
      end
      d.align(); d.next_busy = 1'b1; d.idle(40);
      stop();
    end
    d.begin_part($sformatf("idle_interrupted_phase_%0d", phase));   // a request comes in the last cycle in which the REFRESH may still come
    enable(); d.until_slot(tick(1) + 4 * 39); d.next_busy = 1'b1; d.until_slot(tick(2) - 8);
    stop();
    for (int k = 0; k < 4; k++) begin              // all 40 cycles have gone by, and only then a request (0, 1) or a disable (2, 3) comes
      d.want(REF_IDLE, 1, 0);
      d.begin_part($sformatf("idle_deadline_over_%0d_phase_%0d", k, phase));
      enable(); d.until_slot(tick(1) + 4 * 40); d.next_busy = 1'b1; d.next_enable = k < 2;
      if (k % 2 == 0) d.cmd_at(tick(1) + 4 * 40 + phase, REFRESH);
      d.idle(40);
      stop();
    end
    for (int p = 0; p < 8; p += (p == 0 ? 3 : 4)) for (int late = 0; late < 3; late++) begin
      done(); d.settle(); d.postpone = 3'(p);                 // the register changes while the block is idle
      if (late) d.want(REF_URGENT, 1, 0); else d.want_exact(REF_URGENT, 1'b1, 1'b0);
      d.begin_part($sformatf("urgent_deadline_%0d_%0d_phase_%0d", p, late, phase));
      enable(); d.next_busy = 1'b1;
      if (late < 2) d.cmd_at(tick(p + 1) + 4 * (39 + late) + phase, REFRESH); else d.until_slot(tick(p + 2) - 8);
      d.idle(40);
      stop();
      if (late) d.want(REF_URGENT, 1, 0); else d.want_exact(REF_URGENT, 1'b1, 1'b0);
      d.begin_part($sformatf("urgent_deadline_after_trfc_%0d_%0d_phase_%0d", p, late, phase));
      enable(); d.next_busy = 1'b1; d.until_slot(tick(p + 1) + 20 + phase);
      d.phy_cfg.on[REF_URGENT] = 1'b0; d.until_slot(tick(p + 2)); d.phy_cfg.on[REF_URGENT] = 1'b1; d.idle(4 + phase);  // two are due
      begin
        automatic longint first = d.t;
        d.cmd(REFRESH);
        if (late < 2) d.cmd_at(cycle_slot(first + d.phy_lim.trfc, 39 + late, phase), REFRESH); else d.idle(400);
      end
      d.idle(40);
      stop();
    end
    for (int k = 0; k < 7; k++) begin              // the last cycle in which the traffic may go on, the next one, and nothing until the REFRESH
      automatic command_e c = k % 3 == 0 ? READ : k % 3 == 1 ? WRITE : ACTIVATE;
      done(); d.settle(); d.postpone = 3'(k % 4);
      if (k inside {1, 2, 3}) d.want(URGENT_CMD, 1, 0);
      if (k == 0) d.want_exact(URGENT_CMD, 1'b1, 1'b0);
      d.begin_part($sformatf("urgent_stop_%0d_phase_%0d", k, phase));
      enable(); d.next_busy = 1'b1;
      if (k == 0) d.cmd_at(tick(d.postpone + 1) + 4 + phase, c, 1, 8);
      else if (k < 4) d.cmd_at(tick(d.postpone + 1) + 8 + phase, c, 1, 8);
      else if (k == 4) d.cmd_at(tick(d.postpone + 1) + 40, PRECHARGE, 1);
      d.until_slot(tick(d.postpone + 1) + 60); refreshes(1);
      d.cmd(c, 1, 8); d.idle(40);                  // the debt is POSTPONE again
      stop();
    end
    // A unit may be retired up to 3 cycles before its REFRESH (5.8#2), and a READ or WRITE is legal when this has ended the urgency.
    // last: the cycles from the command to its REFRESH. From 3 on the debt was too large in the cycle of the command
    d.phy_cfg.on[REF_URGENT] = 1'b0;
    for (int k = 0; k < 6; k++) begin
      // 0, 1: one unit is due. 2: two are, and the REFRESH pays one alone. 3, 4: two are due, the second one since the cycle of the command.
      // One unit retired before this edge made the refresh urgent anew, so the first three cycles begin again. 5: no REFRESH at all
      automatic int     last = k == 0 ? 3 : k == 1 ? 4 : k == 3 ? 2 : 3;
      automatic longint first;
      done(); d.settle(); d.postpone = 3'(phase % 2);
      if (k inside {1, 2, 4, 5}) d.want(URGENT_CMD, 1, 0);
      d.begin_part($sformatf("retired_early_%0d_phase_%0d", k, phase));
      enable(); d.next_busy = 1'b1;
      first = tick(int'(d.postpone) + (k inside {2, 3, 4} ? 2 : 1)) + (k inside {3, 4} ? 0 : 16);
      d.until_slot(tick(int'(d.postpone) + 1) - 64); d.cmd(ACTIVATE, 1, 5);  // before the refresh is urgent
      d.cmd_at(first + phase, phase % 2 ? WRITE : READ, 1, 8);
      if (k < 5) begin d.cmd(PRECHARGE, 1); d.cmd_at(first + 4 * last + 3 - phase, REFRESH); end
      d.idle(40);
      stop();
    end
    d.phy_cfg.on[REF_URGENT] = 1'b1;
    // A refresh is due, and requests need other rows in every open bank. The block may close all banks for them and go on (5.6#4, #9)
    d.phy_cfg.on[ROW_UNUSED] = 1'b1; d.phy_cfg.on[REF_NEXT] = 1'b1;
    done(); d.settle(); d.postpone = 3'd7;
    for (int k = 0; k < 2; k++) begin              // 0: one bank is open, 1: two are
      d.begin_part($sformatf("all_closed_for_requests_%0d_phase_%0d", k, phase));
      enable(); d.next_busy = 1'b1;
      for (int b = 1; b < 2 + k; b++) begin d.cmd(ACTIVATE, b, 7); d.idle(15); d.cmd(READ, b, 8); d.idle(15); end
      d.until_slot(tick(1) + 60 + phase); d.cmd(PRECHARGE_ALL); d.idle(19);
      for (int b = 1; b < 2 + k; b++) begin d.cmd(ACTIVATE, b, 9); d.idle(15); d.cmd(READ, b, 8); d.idle(15); end
      d.cmd(PRECHARGE_ALL); d.idle(19); refreshes(1);
      stop();
    end
    d.phy_cfg.on[ROW_UNUSED] = 1'b0; d.phy_cfg.on[REF_NEXT] = 1'b0;
    // The interval ends after the disable. The READ shows that the refresh went on, and that it was urgent
    done(); d.settle(); d.postpone = 3'd1;
    d.want(URGENT_CMD, 1, 0); d.want(REF_URGENT, 1, 0);
    d.begin_part($sformatf("urgent_after_disable_phase_%0d", phase));
    enable(); d.next_busy = 1'b1; d.until_slot(tick(2) - 40); d.next_enable = 1'b0; d.cmd_at(tick(2) + 8 + phase, READ, 1, 8);
    d.until_slot(tick(2) + 4 * 60); refreshes(2); d.align();
    stop();
    done(); d.settle(); d.postpone = 3'd7;
  endtask

  // An interval ends after a disable, and nobody outside sees whether the debt still grows (5.1#6). A limit goes by, a REFRESH comes, and
  // only then something shows that the refresh had gone on. proof: 0 nothing, the control goes to software. 1 an ACTIVATE for a request.
  // 2 the REFRESH for this interval, which is not the first one when an interval before the disable is unpaid
  task automatic proven(longint at, int proof, int more);
    d.cmd_at(at, REFRESH);
    if (proof == 1) d.cmd_at(at + d.phy_lim.trfc + 8, ACTIVATE, 1, 7);
    if (proof == 2) begin d.idle(d.phy_lim.trfc - 1); refreshes(more); end
    d.idle(8);
    if (proof != 1) begin d.idle(d.phy_lim.trfc); done(); end
    stop();
  endtask

  task automatic late_before_proof(int phase);
    interval(100);
    d.rules_on(rules_from(TRFC, TRFC) | rules_from(REF_EARLY, REF_EARLY) | rules_from(REF_URGENT, URGENT_CMD));
    for (int p = 0; p < 2; p++) for (int proof = 0; proof < 3; proof++) for (int late = 0; late < 3; late++) begin
      done(); d.settle(); d.postpone = 3'(p);
      // With POSTPONE 0 the late REFRESH itself pays for the interval after the disable. With 1 it may pay for the one before
      if (late > 0 && (p == 0 || proof > 0)) d.want(REF_URGENT, 1, 0);
      d.begin_part($sformatf("urgent_then_proof_%0d_%0d_%0d_phase_%0d", p, proof, late, phase));
      enable(); d.next_busy = 1'b1; d.until_slot(tick(p + 1) - 40); disable_block();
      proven(tick(p + 1) + 4 * (39 + late) + phase, proof, p);
    end
    // What nobody has proven is forgotten with the next enable
    done(); d.settle(); d.postpone = 3'd1;
    d.begin_part($sformatf("urgent_never_proven_phase_%0d", phase));
    enable(); d.next_busy = 1'b1; d.until_slot(tick(2) - 40); disable_block(); d.cmd_at(tick(2) + 4 * 41 + phase, REFRESH); d.idle(d.phy_lim.trfc);
    done(); d.idle(8);
    enable(); d.next_busy = 1'b1; d.idle(40); disable_block(); d.cmd_at(tick(1) - 40, ACTIVATE, 1, 7);
    stop();
    done(); d.settle(); d.postpone = 3'd7;
    interval(64);
    only(rules_from(REF_GAP, REF_GAP));            // the 9 intervals end one slot after the first REFRESH, with it, one slot before it
    for (int proof = 0; proof < 3; proof++) for (int late = 0; late < 3; late++) begin
      if (late > 0 && proof > 0) d.want(REF_GAP, 1, 0);
      d.begin_part($sformatf("gap_then_proof_%0d_%0d_phase_%0d", proof, late, phase));
      enable(); d.next_busy = 1'b1; d.until_slot(tick(8) + 4 * phase); disable_block();
      proven(tick(9) - 1 + late, proof, 8);
    end
    only(rules_from(REF_DEBT, REF_DEBT));          // a debt of 9, paid in the third cycle after the end of the interval, and in the fourth
    for (int proof = 0; proof < 3; proof++) for (int late = 0; late < 2; late++) begin
      if (late > 0 && proof > 0) d.want(REF_DEBT, 1, 0);
      d.begin_part($sformatf("debt_then_proof_%0d_%0d_phase_%0d", proof, late, phase));
      enable(); d.next_busy = 1'b1; d.until_slot(tick(8) + 40); disable_block();
      proven(tick(9) + 12 + 4 * late + phase, proof, 8);
    end
    done(); d.settle();
    interval(200);
  endtask

  // A reset of the block in the cycle of the next slot: RESET_n, CKE, CTRL.ENABLE and STATUS.BUSY are 0, and POSTPONE is 7 again
  task automatic reset_block();
    d.align();
    d.reset_n = 1'b0; d.cke = 1'b0; d.next_enable = 1'b0; d.next_busy = 1'b0; d.postpone_reset = 1'b1;
    d.idle(24);
    d.reset_n = 1'b1; d.cke = 1'b1; d.next_busy = 1'b1; d.idle(24);
  endtask

  // What was late before a reset is reported although the reset ends the refresh. A limit that has not gone by yet when it comes is not
  task automatic resets(int phase);
    d.rules_on(rules_from(REF_IDLE, URGENT_CMD));
    // An ACTIVATE in the third cycle of an urgent refresh. The REFRESH that would excuse it may come up to 3 cycles later. 2: a legal one
    for (int k = 0; k < 4; k++) begin
      done(); d.settle(); d.postpone = 3'd0;
      if (k inside {1, 3}) d.want(URGENT_CMD, 1, 0);
      d.begin_part($sformatf("reset_after_command_%0d_phase_%0d", k, phase));
      enable(); d.next_busy = 1'b1; d.cmd_at(tick(1) + (k == 2 ? 4 : 8) + phase, ACTIVATE, 1, 8); d.align();
      d.until_slot(tick(1) + 4 * (k == 0 ? 5 : k == 3 ? 7 : 6));
      reset_block();
      d.end_part();
    end
    // No REFRESH in the 40 cycles of an idle block (0 to 2) and of an urgent refresh (3 to 5)
    for (int k = 0; k < 6; k++) begin
      done(); d.settle(); d.postpone = k < 3 ? 3'd7 : 3'd0;
      if (k % 3 > 0) d.want(k < 3 ? REF_IDLE : REF_URGENT, 1, 0);
      d.begin_part($sformatf("reset_at_deadline_%0d_phase_%0d", k, phase));
      enable(); d.next_busy = k > 2; d.until_slot(tick(1) + 4 * (39 + k % 3));
      reset_block();
      d.end_part();
    end
    done(); d.settle();
  endtask

  // The same for 9 intervals without a REFRESH, with a reset or a disable, and at the pins for the limits of the device
  task automatic resets_after_9();
    d.rules_on(rules_from(REF_GAP, REF_GAP));
    for (int k = 0; k < 4; k++) begin              // in the last cycle that a REFRESH may use, and in the next one
      automatic string what = "reset";
      if (k > 1) what = "disable";
      if (k % 2) d.want(REF_GAP, 1, 0);
      d.begin_part($sformatf("gap_%s_%0d", what, k % 2));
      enable(); d.next_busy = 1'b1; d.until_slot(tick(9) - 4 + 4 * (k % 2));
      if (k < 2) reset_block(); else begin d.next_enable = 1'b0; d.idle(40); done(); end
      d.end_part();
    end
    // CK stands still, and RESET_n falls just before the 9 intervals of the device end, or just after it
    d.rules_on(rules_from(DEV_POSTPONED, DEV_ROW));
    for (int k = 0; k < 2; k++) begin
      automatic longint first;
      automatic rule_e  late[3] = '{DEV_POSTPONED, DEV_GAP, DEV_ROW};
      if (k) foreach (late[n]) d.want(late[n], 0, 1);
      d.begin_part($sformatf("device_reset_%0d", k));
      d.align(); first = d.t; d.cmd(ACTIVATE, 1, 5); d.idle(20); d.align();
      d.ck = 1'b0; d.until_slot(first + 9 * d.pin_cfg.trefi_ps / d.period + 4 * k);
      d.reset_n = 1'b0; d.cke = 1'b0; d.idle(24);
      d.ck = 1'b1; d.idle(8); d.reset_n = 1'b1; d.cke = 1'b1; d.idle(24);
      d.end_part();
    end
    // The same with a second fall of RESET_n long after the first one. The first one ends what the DRAM keeps. CK comes back with
    // RESET_n at 0, or when it is 1 again
    for (int k = 0; k < 4; k++) begin
      automatic longint first;
      automatic rule_e  late[3] = '{DEV_POSTPONED, DEV_GAP, DEV_ROW};
      if (k % 2) foreach (late[n]) d.want(late[n], 0, 1);
      d.begin_part($sformatf("device_two_resets_%0d_%0d", k / 2, k % 2));
      d.align(); first = d.t; d.cmd(ACTIVATE, 1, 5); d.idle(20); d.align();
      d.ck = 1'b0; d.until_slot(first + 9 * d.pin_cfg.trefi_ps / d.period + 4 * (k % 2));
      d.reset_n = 1'b0; d.cke = 1'b0; d.idle(200); d.reset_n = 1'b1; d.idle(200); d.reset_n = 1'b0; d.idle(200);
      if (k > 1) begin d.reset_n = 1'b1; d.idle(8); end
      d.ck = 1'b1; d.idle(8); d.reset_n = 1'b1; d.cke = 1'b1; d.idle(24);
      d.end_part();
    end
  endtask

  // CK stands still, and RESET_n falls exactly 9 intervals of the device after the ACTIVATE, or 1 ps later. RESET_n falls at the start of a
  // slot and CK rises 416 ps later, so a whole number of slots less this time is 9 intervals, or 1 ps more. A time that is not kept in
  // whole ps goes wrong only at some edges, and not for periods such as 1250 ps. So the period is 833 ps, and the edges move from part to part
  task automatic by_the_ps();
    d.rules_on(rules_from(DEV_POSTPONED, DEV_ROW));
    for (int n = 0; n < 8; n++) for (int k = 0; k < 2; k++) begin
      automatic longint first;
      automatic int     slots = k ? 294 : 292;
      automatic rule_e  late[3] = '{DEV_POSTPONED, DEV_GAP, DEV_ROW};
      d.align(); d.period = 834; d.idle(4 * n + 4); d.period = 833; d.settle();
      if (k) foreach (late[m]) d.want(late[m], 0, 1);
      d.begin_part($sformatf("device_reset_by_ps_%0d_%0d", k, n));
      d.pin_cfg.trefi_ps = (slots * 833 - 416 - k) / 9;
      first = d.t; d.cmd(ACTIVATE, 1, 5); d.idle(19);
      d.ck = 1'b0; d.until_slot(first + slots);
      d.reset_n = 1'b0; d.cke = 1'b0; d.idle(24); d.align();
      d.ck = 1'b1; d.idle(8); d.reset_n = 1'b1; d.cke = 1'b1; d.idle(24);
      d.end_part();
    end
    d.pin_cfg.trefi_ps = 400_000; d.period = 1250;
  endtask

  // With TRFC / 4 + 40 at TREFI or above there is no limit (5.8). The debt stops at 9, and what is lost is not paid
  task automatic without_limit();
    automatic limits_t l = d.phy_lim, kept = l;
    only(refresh_rules());
    l.trfc = 4 * trefi - 160; d.set_limits(l);
    d.begin_part("no_limit");
    enable(); d.until_slot(tick(12) + 40);
    l.trfc = 64; d.set_limits(l); d.phy_cfg.on[REF_DEBT] = 1'b0; d.phy_cfg.on[REF_GAP] = 1'b0;
    refreshes(9);
    stop();
    only(refresh_rules());
    l.trfc = 4 * trefi - 161; d.set_limits(l);
    d.want(REF_DEBT, 1, 0); d.want(REF_GAP, 1, 0);
    d.begin_part("limit");
    enable(); d.until_slot(tick(9) + 40);
    stop();
    l.trfc = 4 * trefi - 160; d.set_limits(l);
    d.want(REF_EARLY, 1, 0);
    d.begin_part("lost_refresh_paid");
    enable(); d.until_slot(tick(12) + 40);
    l.trfc = 64; d.set_limits(l); d.phy_cfg.on[REF_DEBT] = 1'b0; d.phy_cfg.on[REF_GAP] = 1'b0;
    refreshes(10);
    stop();
    // An interval ends while the debt is 9, and a unit retires at the same edge: nothing is lost
    only(refresh_rules() & ~rules_from(REF_DEBT, REF_GAP));
    for (int k = 0; k < 2; k++) begin
      if (k == 1) d.want(REF_EARLY, 1, 0);
      d.begin_part($sformatf("tick_and_refresh_at_9_%0d", k));
      enable(); d.cmd_at(tick(10) + 12 + 4 * k, REFRESH); d.idle(d.phy_lim.trfc);
      refreshes(9);
      stop();
    end
    d.set_limits(kept);
  endtask

  // At the pins -------------------------------------------------------------------------------------------------

  task automatic open_and_close();
    d.cmd(ACTIVATE, 2, 9); d.idle(20); d.cmd(READ, 2, 8); d.idle(40); d.cmd(PRECHARGE, 2); d.idle(30);
  endtask

  // The slot of the last clock that is not later than n intervals after the slot `from`
  function automatic longint device(longint from, int n);
    return from + n * d.pin_cfg.trefi_ps / d.period;
  endfunction

  task automatic device_rules(string name, int phase);
    automatic longint first;
    // 9 intervals from one REFRESH to the next one: in time, one clock later, never. Two refreshes ahead of time keep the
    // number of postponed ones below 9
    for (int k = 0; k < 3; k++) begin
      only(refresh_rules());
      if (k == 0) d.want_exact(DEV_GAP, 1'b0, 1'b1); else d.want(DEV_GAP, 0, 1);
      d.begin_part($sformatf("%s_device_gap_%0d", name, k));
      d.align(); d.idle(phase); open_and_close(); refreshes(2); first = d.t; refreshes(1);
      d.until_slot(device(first, 9) + (k == 1 ? 1 : 0));
      if (k == 2) d.idle(100); else refreshes(1);
      d.end_part();
    end
    // The ninth interval after the first ACTIVATE ends, and no REFRESH has come: 9 are postponed
    only(refresh_rules() & ~rules_from(DEV_GAP, DEV_GAP));
    for (int k = 0; k < 3; k++) begin
      if (k == 0) d.want_exact(DEV_POSTPONED, 1'b0, 1'b1); else d.want(DEV_POSTPONED, 0, 1);
      d.begin_part($sformatf("%s_device_postponed_%0d", name, k));
      d.align(); d.idle(phase); first = d.t; open_and_close();
      d.until_slot(device(first, 9) + (k == 1 ? 1 : 0));
      if (k == 2) d.idle(100); else refreshes(4);
      d.end_part();
    end
    // Refreshes ahead of time count for later ones, but no more than the setting says
    for (int k = 0; k < 2; k++) begin
      if (k == 1) d.want(DEV_POSTPONED, 0, 1);
      d.pin_cfg.ahead = 3;
      d.begin_part($sformatf("%s_device_ahead_%0d", name, k));
      d.align(); d.idle(phase); first = d.t; open_and_close(); refreshes(6);
      d.until_slot(device(first, 9 + 3) + k); refreshes(1);
      d.end_part();
      d.pin_cfg.ahead = 8;
    end
    // 8 refreshes ahead of time, and one more beside the end of the first interval. Before the end it is the ninth ahead and
    // counts for nothing. At the end or later it pays for this interval, so the limit is reached one interval later
    only(refresh_rules() & ~rules_from(DEV_GAP, DEV_GAP));
    for (int k = -1; k < 2; k++) for (int late = 0; late < 2; late++) begin
      automatic longint beside;
      if (late) d.want(DEV_POSTPONED, 0, 1); else d.want_exact(DEV_POSTPONED, 1'b0, 1'b1);
      d.begin_part($sformatf("%s_device_full_%0d_beside_the_end_%0d", name, k, late));
      d.align(); d.idle(phase); first = d.t; open_and_close(); refreshes(8);
      beside = device(first, 1) + k; d.cmd_at(beside, REFRESH);
      d.until_slot(device(first, (beside - first) * d.period >= d.pin_cfg.trefi_ps ? 18 : 17) + late); refreshes(1);
      d.end_part();
    end
    // At most 16 in two intervals: the seventeenth when they are over, and one clock before
    only(refresh_rules());
    for (int k = 0; k < 3; k++) begin
      automatic longint two = d.slots_for(2 * d.pin_cfg.trefi_ps);
      if (k < 2) d.want_exact(DEV_WINDOW, 1'b0, 1'b1); else d.want(DEV_WINDOW, 0, 1);
      d.begin_part($sformatf("%s_device_window_%0d", name, k));
      d.align(); d.idle(phase); first = d.t;
      if (k == 0) for (int n = 0; n < 36; n++) d.cmd_at(first + (n / 16) * two + (n % 16) * 21, REFRESH);
      else begin refreshes(16); d.cmd_at(first + two - (k == 2 ? 1 : 0), REFRESH); end
      d.end_part();
    end
    // A row stays open for at most 9 intervals. Three banks: closed in time, one clock too late, never
    only(rules_from(DEV_ROW, DEV_ROW));
    d.want_exact(DEV_ROW, 1'b0, 1'b1); d.want(DEV_ROW, 0, 2);
    d.begin_part($sformatf("%s_device_row", name));
    d.align(); d.idle(phase); first = d.t;
    d.cmd(ACTIVATE, 7, 1); d.idle(9); d.cmd(ACTIVATE, 3, 1); d.idle(9); d.cmd(ACTIVATE, 0, 1);
    d.cmd_at(device(first, 9), PRECHARGE, 7); d.cmd_at(device(first + 10, 9) + 1, PRECHARGE, 3); d.idle(100);
    d.end_part();
  endtask

  // Whoever has the control, the count goes on at the pins, and it begins when there is something to keep
  task automatic across_control();
    automatic longint first;
    only(refresh_rules());
    for (int k = 0; k < 2; k++) begin
      if (k == 1) d.want(DEV_POSTPONED, 0, 1); if (k == 1) d.want(DEV_GAP, 0, 1);
      d.begin_part($sformatf("across_control_%0d", k));
      enable(); d.idle(8); first = d.t; open_and_close();
      for (int n = 1; n < 4; n++) begin d.until_slot(tick(n)); refreshes(1); end
      disable_block(); d.idle(8); done();
      d.until_slot(device(first, 8)); if (k == 0) refreshes(5);
      d.until_slot(device(first, 12)); enable(); d.until_slot(tick(1)); if (k == 0) refreshes(1);
      d.end_part();
      d.next_enable = 1'b0; d.next_busy = 1'b1;
    end
    d.begin_part("nothing_to_keep");
    d.until_slot(device(d.t, 12));
    d.end_part();
  endtask

  // The interval of the device at its full length, once for each speed
  task automatic full_length(int speed);
    automatic longint first;
    d.set_speed(speed); d.settle();
    only(refresh_rules() & ~rules_from(DEV_POSTPONED, DEV_POSTPONED));
    d.want_exact(DEV_GAP, 1'b0, 1'b1); d.want(DEV_GAP, 0, 1);
    d.begin_part($sformatf("full_gap_%0d", speed));
    open_and_close(); first = d.t; refreshes(1); d.cmd_at(device(first, 9), REFRESH); first = d.t - 1; d.cmd_at(device(first, 9) + 1, REFRESH);
    d.end_part();
    only(rules_from(DEV_ROW, DEV_ROW));
    d.want_exact(DEV_ROW, 1'b0, 1'b1); d.want(DEV_ROW, 0, 1);
    d.begin_part($sformatf("full_row_%0d", speed));
    first = d.t; d.cmd(ACTIVATE, 6, 1); d.idle(9); d.cmd(ACTIVATE, 1, 1);
    d.cmd_at(device(first, 9), PRECHARGE, 6); d.cmd_at(device(first + 10, 9) + 1, PRECHARGE, 1);
    d.end_part();
  endtask

  task automatic interval(int cycles, int trfc = 64);  // of the register
    automatic limits_t l = device_limits(1600);
    l.trfc = trfc; l.trefi = cycles; trefi = cycles;
    d.set_limits(l);
  endtask

  initial begin
    automatic int full = 0;
    d.set_speed(1600); interval(200);
    d.first_reset();
    if ($value$plusargs("FULL=%d", full)) begin full_length(1600); full_length(2400); d.finish(); end
    if ($test$plusargs("BY_PS")) begin by_the_ps(); d.finish(); end
    if ($test$plusargs("DEADLINES")) begin for (int phase = 0; phase < 4; phase++) begin deadlines(phase); resets(phase); late_before_proof(phase); end d.finish(); end
    for (int phase = 0; phase < 4; phase++) begin
      interval(phase == 0 ? 64 : $urandom_range(150, 64));
      programmed($sformatf("programmed_%0d_phase_%0d", trefi, phase), phase);
      interval(200);
      drains(phase);
    end
    without_limit();
    d.pin_cfg.trefi_ps = 400_000; interval(80, 20);  // 80 cycles of 5 ns: both places have the same interval
    for (int phase = 0; phase < 4; phase++) begin
      d.period = phase[0] ? 833 : 1250; d.settle();
      device_rules($sformatf("%0d_phase_%0d", d.period, phase), phase);
    end
    d.period = 1250; d.settle();
    across_control();
    interval(200); d.pin_cfg.trefi_ps = 400_000; d.settle();
    resets_after_9(); by_the_ps();
    d.finish();
  end
endmodule
