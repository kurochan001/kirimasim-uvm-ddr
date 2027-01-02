// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The rules of the item table that hold in every cycle of every test, as assertions with a label each. Beside each of them stand covers
// that show that its case occurred. All of it comes from the ports, but for STATUS.BUSY and STATUS.REF_DEBT of the probe and the four
// counters of commands, which software can read only now and then.
//
// The scoreboard and ddr_rules judge most of these rules in their own way. This module shares two things with them: the decoder of the
// commands and the reset values of ddr_mc_spec.svh.
module ddr_mc_port_rules
  import ddr_mc_ports_pkg::*, ddr_mc_env_pkg::*;
(
  ddr_mc_probe_if    probe,
  input logic [31:0] stat_rd, stat_wr, stat_act, stat_ref          // what the registers STAT_* get
);
  wire           clk = probe.clk;
  // Everything below looks at the cycle that has just ended, so a message comes one cycle late. The signals of this module then change
  // once in a cycle, however often the ports move before they settle
  ddr_mc_ports_t p;
  logic [3:0]    ref_debt;
  logic          busy;
  logic [31:0]   count_rd, count_wr, count_act, count_ref;
  logic          counters_set;                         // the bench has set the counters in this cycle
  logic [31:0]   counters_to;
  logic          close_refreshes;                      // the test sends REFRESH commands of software closer than TRFC
  always_ff @(posedge clk) begin
    counters_set <= probe.counters_set; counters_to <= probe.counters_to; close_refreshes <= probe.close_refreshes;
    p <= probe.now; ref_debt <= probe.ref_debt; busy <= probe.busy;
    count_rd <= stat_rd; count_wr <= stat_wr; count_act <= stat_act; count_ref <= stat_ref;
  end
  wire           rst_n = p.rst_n;
  logic          started = 1'b0;                       // a reset has come. Nothing is specified before it (section 3)
  always_ff @(posedge clk) if (!rst_n) started <= 1'b1;

  // RST-03 and RST-04: the outputs ------------------------------------------------------------------------------------------

  wire at_reset_values = {p.arready, p.awready, p.wready, p.rvalid, p.bvalid, p.irq, p.pslverr, p.prdata, p.pready, p.phy_reset_n, p.phy_cke, p.phy_cs_n,
                          p.phy_wrdata_en, p.phy_rddata_en} === {5'b0, 2'b0, 32'h0, 1'b1, 2'b0, 4'hf, 8'h00};
  wire controls_known = !$isunknown({p.arready, p.awready, p.wready, p.rvalid, p.bvalid, p.pready, p.irq, p.pslverr, p.phy_reset_n, p.phy_cke, p.phy_cs_n,
                                     p.phy_wrdata_en, p.phy_rddata_en});
  wire reading_unknown = p.rvalid === 1'b1 && p.rready === 1'b1 && $isunknown(p.rdata);

  ap_reset_outputs: assert property (@(posedge clk) !rst_n |=> at_reset_values)
    else $error("ap_reset_outputs: an output has another value than section 3 gives, in the cycle after a reset");
  ap_controls_known: assert property (@(posedge clk) started |-> controls_known) else $error("ap_controls_known: X or Z on an output that section 3 names");
  cp_controls_known_x: cover property (@(posedge clk) started && rst_n && reading_unknown);

  // The reset comes at this edge, and the output has another value than the one it will have
  cp_reset_arready: cover property (@(posedge clk) started && !rst_n && p.arready);
  cp_reset_awready: cover property (@(posedge clk) started && !rst_n && p.awready);
  cp_reset_wready: cover property (@(posedge clk) started && !rst_n && p.wready);
  cp_reset_rvalid: cover property (@(posedge clk) started && !rst_n && p.rvalid);
  cp_reset_bvalid: cover property (@(posedge clk) started && !rst_n && p.bvalid);
  cp_reset_irq: cover property (@(posedge clk) started && !rst_n && p.irq);
  cp_reset_pslverr: cover property (@(posedge clk) started && !rst_n && p.pslverr);
  cp_reset_prdata: cover property (@(posedge clk) started && !rst_n && p.prdata != 0);
  cp_reset_phy_reset_n: cover property (@(posedge clk) started && !rst_n && p.phy_reset_n);
  cp_reset_phy_cke: cover property (@(posedge clk) started && !rst_n && p.phy_cke);
  cp_reset_phy_cs_n: cover property (@(posedge clk) started && !rst_n && p.phy_cs_n != 4'hf);
  cp_reset_phy_wrdata_en: cover property (@(posedge clk) started && !rst_n && p.phy_wrdata_en != 0);
  cp_reset_phy_rddata_en: cover property (@(posedge clk) started && !rst_n && p.phy_rddata_en != 0);

  // The registers, as the accesses on APB have left them ------------------------------------------------------------------------

  logic        enable;
  logic [1:0]  map_rows;
  logic [12:0] trefi;
  logic [2:0]  postpone;
  logic [6:0]  trc;
  logic [4:0]  trp;
  logic [9:0]  trfc;
  wire         written = p.psel && p.penable && p.pready && p.pwrite && !p.pslverr;
  wire         disables = written && p.paddr == R_CTRL && !p.pwdata[0] && enable;
  wire         commands_by_software = written && p.paddr == R_SW_CMD;
  wire         clears_counters = written && p.paddr == R_STAT_CLEAR && p.pwdata[0];

  function automatic logic [31:0] at_reset(logic [11:0] offset);
    return reset_value(offset);
  endfunction

  always_ff @(posedge clk)
    if (!rst_n) begin
      enable <= 1'b0;
      map_rows <= 2'(at_reset(R_MAP) >> 4); trefi <= 13'(at_reset(R_REFRESH)); postpone <= 3'(at_reset(R_REFRESH) >> 16);
      trp <= 5'(at_reset(R_TIM0) >> 8); trc <= 7'(at_reset(R_TIM1)); trfc <= 10'(at_reset(R_TIM1) >> 16);
    end else if (written)
      case (p.paddr)
        R_CTRL:    enable <= p.pwdata[0];
        R_MAP:     map_rows <= p.pwdata[5:4];
        R_REFRESH: begin trefi <= p.pwdata[12:0]; postpone <= p.pwdata[18:16]; end
        R_TIM0:    trp <= p.pwdata[12:8];
        R_TIM1:    begin trc <= p.pwdata[6:0]; trfc <= p.pwdata[25:16]; end
        default: ;
      endcase

  // The commands of this cycle -------------------------------------------------------------------------------------------------

  // By phase, and how many of each kind. `closed` has the banks after them, and so on
  logic [2:0] reads_now, writes_now, acts_now, refreshes_now;
  int         last_act, last_pre, last_ref;            // the phase, or -1
  logic [7:0] open, open_next, used, used_next;        // used: a READ or WRITE has come since the ACTIVATE
  logic       refresh_owed, refresh_owed_next;         // CMD-03: a PRECHARGE has come after which the REFRESH has to be the next one
  logic       owed_unused, owed_unused_next;           // ... because the row had no READ or WRITE
  logic       in_vain, shut_unused;                    // another command came instead. The REFRESH came, and the row was not used
  logic       none_waits;                              // no request waits at the begin of this cycle
  logic       working;                                 // the commands are those of the block and not of software

  always_comb begin
    command_t c;
    bit [2:0] bank;
    bit [7:0] closed;
    reads_now = 0; writes_now = 0; acts_now = 0; refreshes_now = 0; last_act = -1; last_pre = -1; last_ref = -1;
    open_next = open; used_next = used; refresh_owed_next = refresh_owed; owed_unused_next = owed_unused; in_vain = 1'b0; shut_unused = 1'b0;
    c = '0; bank = '0; closed = '0;
    if (p.phy_cs_n !== 4'hf)
      for (int phase = 0; phase < 4; phase++) begin
        c = command_in(p, phase);
        bank = {c.group, c.bank};
        closed = '0;
        case (c.kind)
          ddr_pkg::READ:          begin reads_now++; used_next[bank] = 1'b1; end
          ddr_pkg::WRITE:         begin writes_now++; used_next[bank] = 1'b1; end
          ddr_pkg::ACTIVATE:      begin acts_now++; last_act = phase; open_next[bank] = 1'b1; used_next[bank] = 1'b0; end
          ddr_pkg::PRECHARGE:     closed = open_next & (8'h1 << bank);
          ddr_pkg::PRECHARGE_ALL: closed = open_next;
          ddr_pkg::REFRESH:       begin refreshes_now++; last_ref = phase; end
          default: ;
        endcase
        if (c.kind inside {ddr_pkg::PRECHARGE, ddr_pkg::PRECHARGE_ALL}) last_pre = phase;
        if (working && c.kind inside {ddr_pkg::ACTIVATE, ddr_pkg::READ, ddr_pkg::WRITE} && refresh_owed_next) in_vain = 1'b1;
        if (c.kind == ddr_pkg::REFRESH && owed_unused_next) shut_unused = 1'b1;
        if (!(c.kind inside {ddr_pkg::DES, ddr_pkg::NONE, ddr_pkg::PRECHARGE, ddr_pkg::PRECHARGE_ALL})) begin refresh_owed_next = 1'b0; owed_unused_next = 1'b0; end
        if (working && closed != 0) begin
          if ((closed & ~used_next) != 0) begin refresh_owed_next = 1'b1; owed_unused_next = 1'b1; end
          if (enable && none_waits) refresh_owed_next = 1'b1;
        end
        open_next &= ~closed;
      end
  end

  always_ff @(posedge clk)
    if (!rst_n) begin open <= '0; used <= '0; refresh_owed <= 1'b0; owed_unused <= 1'b0; end
    else begin open <= open_next; used <= used_next; refresh_owed <= refresh_owed_next; owed_unused <= owed_unused_next; end

  // Bursts and requests -----------------------------------------------------------------------------------------------------------

  typedef struct packed {
    bit       served, half;                            // half: the first beat is the upper half of its line
    bit [7:0] len;
  } data_t;
  data_t data_wanted[$];                               // write bursts that still get data, and the beats of the first one so far
  int    beats;
  int    out_reads, out_writes;                        // outstanding bursts (2.3#15)
  int    reads_wait, writes_wait, writes_left;         // requests that wait (1.4#12), and those of the outstanding writes too

  function automatic logic is_served(logic [31:0] addr, logic [2:0] size, logic [1:0] burst);
    return burst == 2'b01 && size == 3'd3 && inside_memory(map_rows, addr);
  endfunction

  function automatic int lines_of(logic [31:0] addr, logic [7:0] len);
    return (int'(addr[3]) + int'(len)) / 2 + 1;
  endfunction

  wire takes_read = p.arvalid && p.arready, takes_write = p.awvalid && p.awready;
  assign none_waits = reads_wait <= 0 && writes_wait <= 0;

  always @(posedge clk) begin
    automatic int new_writes = 0;
    if (!rst_n) begin
      data_wanted.delete(); beats <= 0; out_reads <= 0; out_writes <= 0; reads_wait <= 0; writes_wait <= 0; writes_left <= 0;
    end else if (started) begin
      if (p.wvalid && p.wready && data_wanted.size() > 0) begin
        automatic data_t d = data_wanted[0];
        automatic bit    last = beats == int'(d.len);
        if (d.served && (last || d.half ^ beats[0])) new_writes = 1;
        beats <= last ? 0 : beats + 1;
        if (last) void'(data_wanted.pop_front());
      end
      if (takes_write) data_wanted.push_back('{is_served(p.awaddr, p.awsize, p.awburst), p.awaddr[3], p.awlen});
      out_reads <= out_reads + int'(takes_read) - int'(p.rvalid && p.rready && p.rlast);
      out_writes <= out_writes + int'(takes_write) - int'(p.bvalid && p.bready);
      reads_wait <= reads_wait + (takes_read && is_served(p.araddr, p.arsize, p.arburst) ? lines_of(p.araddr, p.arlen) : 0) - int'(reads_now);
      writes_wait <= writes_wait + new_writes - int'(writes_now);
      writes_left <= writes_left + (takes_write && is_served(p.awaddr, p.awsize, p.awburst) ? lines_of(p.awaddr, p.awlen) : 0) - int'(writes_now);
    end
  end

  // AXI-09
  ap_eight_reads: assert property (@(posedge clk) started && rst_n |-> out_reads <= 8) else $error("ap_eight_reads: more than 8 read bursts are outstanding");
  ap_eight_writes: assert property (@(posedge clk) started && rst_n |-> out_writes <= 8) else $error("ap_eight_writes: more than 8 write bursts are outstanding");
  cp_eight_reads: cover property (@(posedge clk) started && rst_n && out_reads == 8);
  cp_eight_writes: cover property (@(posedge clk) started && rst_n && out_writes == 8);

  // CMD-03
  ap_no_row_in_vain: assert property (@(posedge clk) started && rst_n |-> !in_vain)
    else $error("ap_no_row_in_vain: a row was closed without a READ or WRITE, or while no request waited, and the next command is no REFRESH");
  cp_no_row_in_vain_shut: cover property (@(posedge clk) started && rst_n && shut_unused);

  // EN-06: STATUS.BUSY -----------------------------------------------------------------------------------------------------------------

  localparam int BUSY_FALLS = 4;                       // cycles (5.1#14)

  int         cycle, own_rest, any_rest;               // the first slot without a wait of 5.1#8, for the commands of the block and for all
  logic       draining, just_disabled;
  logic       sw_waits;                                // a command of software has not come yet
  logic [11:0] sw_wait, sw_left;                       // SW_CMD.WAIT, and the cycles of it that are left
  int         paid_early;                              // cycles in which the REFRESH of a unit that has left the debt may still come
  logic [3:0] debt_before;
  int         free_for;                                // cycles since the last possible reason, up to BUSY_FALLS + 1

  wire software = sw_waits || sw_left != 0;            // under way (5.2#4)
  wire burst = out_reads > 0 || out_writes > 0;
  wire write_left = writes_left > int'(writes_now);    // in the cycle of the last WRITE both values of BUSY are right (1.4#12)
  wire at_work = just_disabled || burst || write_left || reads_wait > int'(reads_now) || open != 0 || ref_debt != 0;
  // Each command of this cycle has a wait after it that lasts longer than the cycle
  wire ending = draining && (at_work || last_act >= 0 || last_pre >= 0 || last_ref >= 0 || 4 * cycle + 3 < own_rest);
  wire may_be_ending = ending || draining && (writes_left > 0 || reads_wait > 0 || paid_early > 0 || 4 * cycle < any_rest);
  wire must_be_busy = burst || write_left || software || ending;
  wire may_be_busy = must_be_busy || writes_left > 0 || may_be_ending || takes_read || takes_write;

  assign working = enable || draining;

  function automatic int later(int a, int b);
    return a > b ? a : b;
  endfunction

  always_ff @(posedge clk)
    if (!rst_n) begin
      cycle <= 0; own_rest <= 0; any_rest <= 0; draining <= 1'b0; just_disabled <= 1'b0; sw_waits <= 1'b0; sw_left <= '0; sw_wait <= '0; paid_early <= 0;
      debt_before <= '0; free_for <= BUSY_FALLS + 1;
    end else if (started) begin
      automatic int rest = 0;
      cycle <= cycle + 1;
      if (last_act >= 0) rest = later(rest, 4 * cycle + last_act + int'(trc));
      if (last_pre >= 0) rest = later(rest, 4 * cycle + last_pre + int'(trp));
      if (last_ref >= 0) rest = later(rest, 4 * cycle + last_ref + int'(trfc));
      if (working) own_rest <= later(own_rest, rest);
      any_rest <= later(any_rest, rest);
      just_disabled <= disables;
      // The work ends when nothing is left, and STATUS.BUSY falls some cycles later
      if (disables) draining <= 1'b1; else if (draining && !may_be_ending) draining <= 1'b0;
      if (commands_by_software) begin sw_waits <= 1'b1; sw_wait <= p.pwdata[31:20]; end
      else if (sw_waits && !p.phy_cs_n[0]) begin sw_waits <= 1'b0; sw_left <= sw_wait; end
      else if (sw_left != 0) sw_left <= sw_left - 1'b1;
      debt_before <= ref_debt;
      if (refreshes_now != 0) paid_early <= 0;
      else if (ref_debt < debt_before) paid_early <= 3;
      else if (paid_early > 0) paid_early <= paid_early - 1;
      free_for <= may_be_busy ? 0 : free_for > BUSY_FALLS ? free_for : free_for + 1;
    end

  ap_busy_with_work: assert property (@(posedge clk) started && rst_n && must_be_busy |-> busy)
    else $error("ap_busy_with_work: STATUS.BUSY is 0. Outstanding %0d reads and %0d writes, WRITE commands left %0d, software %b, end of the work %b", $sampled(out_reads), $sampled(out_writes), $sampled(writes_left), $sampled(software), $sampled(ending));
  ap_busy_falls: assert property (@(posedge clk) started && rst_n && !may_be_busy && free_for >= BUSY_FALLS |-> !busy)
    else $error("ap_busy_falls: STATUS.BUSY is 1, and the last reason for it is more than 4 cycles old");
  // Each reason alone. A burst has no request that waits, a write burst has its response, and the work after a disable has no burst
  cp_busy_burst: cover property (@(posedge clk) started && rst_n && enable && burst && writes_left == 0 && reads_wait == 0 && busy);
  cp_busy_write_left: cover property (@(posedge clk) started && rst_n && enable && !burst && write_left && busy);
  cp_busy_software: cover property (@(posedge clk) started && rst_n && software && !burst && writes_left == 0 && !draining && busy);
  cp_busy_ending: cover property (@(posedge clk) started && rst_n && ending && !just_disabled && !burst && writes_left == 0 && !software && busy);
  cp_busy_not_for_refresh: cover property (@(posedge clk) started && rst_n && enable && refreshes_now != 0 && !may_be_busy && free_for >= BUSY_FALLS && !busy);

  // EN-07: disabled and idle -------------------------------------------------------------------------------------------------------------

  int  quiet_for;                                      // cycles since the last command or the end of the work, after an enable
  wire quiet = !enable && !busy;
  always_ff @(posedge clk)
    if (!rst_n || !quiet || !p.phy_reset_n) quiet_for <= 0; else quiet_for <= quiet_for + 1;
  wire long_quiet = quiet_for > 10 * int'(trefi);

  ap_quiet: assert property (@(posedge clk) started && rst_n && quiet |-> p.phy_cs_n == 4'hf) else $error("ap_quiet: a command while CTRL.ENABLE and STATUS.BUSY are 0");
  // No refresh for so long, and then the DRAM goes into reset before anything uses it again
  cp_quiet_until_reset: cover property (@(posedge clk) started && long_quiet && p.phy_reset_n ##1 !p.phy_reset_n);

  // REF-04: a refresh that is urgent ---------------------------------------------------------------------------------------------------------

  int  urgent_for;                                     // cycles before this one in which it was urgent without a break, up to 2
  wire urgent = ref_debt > 4'(postpone) && working;
  wire serves = reads_now != 0 || writes_now != 0 || acts_now != 0;
  always_ff @(posedge clk)
    if (!rst_n || !urgent) urgent_for <= 0; else if (urgent_for < 2) urgent_for <= urgent_for + 1;

  ap_urgent_first: assert property (@(posedge clk) started && rst_n && urgent && urgent_for == 2 |-> !serves)
    else $error("ap_urgent_first: an ACTIVATE, READ or WRITE while a refresh is urgent");
  cp_urgent_first_waits: cover property (@(posedge clk) started && rst_n && urgent && urgent_for == 2 && !none_waits);

  // STAT-02: the counters of the commands ------------------------------------------------------------------------------------------------------

  // A command changes its counter at most 3 cycles before or after its own cycle (5.10#7). So in cycle c the counter has every command up to
  // cycle c - 3 and none after c + 3. The clear takes away a number that the ports leave open for these few commands, but it is one number:
  // `least` and `most` are the ends of the range that it can still have, and each cycle can make the range smaller. An empty one is an error.
  // When the bench sets the counters (STAT-03), the range starts again from the value that it gives, and not from what the counter shows
  ddr_mc_count_rule u_reads (.clk, .rst_n, .started, .now(reads_now), .clear(clears_counters), .set(counters_set), .set_to(counters_to), .count(count_rd));
  ddr_mc_count_rule u_writes (.clk, .rst_n, .started, .now(writes_now), .clear(clears_counters), .set(counters_set), .set_to(counters_to), .count(count_wr));
  ddr_mc_count_rule u_acts (.clk, .rst_n, .started, .now(acts_now), .clear(clears_counters), .set(counters_set), .set_to(counters_to), .count(count_act));
  ddr_mc_count_rule u_refreshes (.clk, .rst_n, .started, .now(refreshes_now), .clear(clears_counters), .set(counters_set), .set_to(counters_to), .count(count_ref));

  cp_count_reads: cover property (@(posedge clk) started && rst_n && reads_now != 0 ##1 rst_n && reads_now != 0);
  cp_count_writes: cover property (@(posedge clk) started && rst_n && writes_now != 0 ##1 rst_n && writes_now != 0);
  cp_count_acts: cover property (@(posedge clk) started && rst_n && acts_now != 0 ##1 rst_n && acts_now != 0);
  // Two REFRESH commands never stand in cycles that follow each other. With a DRAM that runs they are at least 16 cycles apart, because TRFC is
  // 64 or more (4.3), and a counter that takes longer than that would mix the two up. Section 5.7 is up to software for its own commands (5.2#5),
  // and to a DRAM in reset or without CKE a test may send any code. Such a command is under way until it stands at the PHY interface, and only
  // then the block takes the next one, which stands there after the edge of its write: 2 cycles later at the earliest (5.2#3, 5.2#4).
  // The tests keep section 5.7 for their commands too, but for the one of SW-04. It says so with close_refreshes. Then two REFRESH commands
  // may stand that close when both are commands of software. The block keeps TRFC for its own ones in every case (5.7#1)
  int  since_refresh;                                  // cycles, and 17 stands for every longer time. 0: there was none
  bit  ran_since;                                      // the DRAM has run since that REFRESH
  bit  by_software;                                    // software has sent it
  wire runs = p.phy_reset_n === 1'b1 && p.phy_cke === 1'b1;
  wire close_allowed = close_refreshes === 1'b1 && by_software && !working;
  always_ff @(posedge clk)
    if (!rst_n) begin
      since_refresh <= 0; ran_since <= 1'b0; by_software <= 1'b0;
    end else if (refreshes_now != 0) begin
      since_refresh <= 1; ran_since <= runs; by_software <= !working;
    end else begin
      if (since_refresh != 0 && since_refresh < 17) since_refresh <= since_refresh + 1;
      ran_since <= ran_since && runs;
    end
  ap_refreshes_apart: assert property (@(posedge clk) started && rst_n && refreshes_now != 0 && since_refresh != 0 |-> since_refresh >= (ran_since && runs && !close_allowed ? 16 : 2))
    else $error("ap_refreshes_apart: a REFRESH comes %0d cycles after the one before. The DRAM has run all the time: %b", $sampled(since_refresh), $sampled(ran_since && runs));
  cp_count_refreshes: cover property (@(posedge clk) started && rst_n && refreshes_now != 0 && since_refresh == 16 && ran_since && runs);
endmodule

// One counter of commands. All numbers are those since the reset, and `least` and `most` belong to the last clear
module ddr_mc_count_rule (
  input logic        clk, rst_n, started,
  input logic [2:0]  now,                              // commands in this cycle
  input logic        clear,                            // this edge sets the counter to 0
  input logic        set,                              // the bench has set the counter to `set_to` in this cycle
  input logic [31:0] set_to,
  input logic [31:0] count                             // the counter in this cycle
);
  localparam int NEAR = 3;

  int         sent[2*NEAR];                            // all commands up to the end of the last cycles, the latest one first
  int         counted[NEAR];                           // the counter in the last cycles
  logic [NEAR-1:0] fresh;                              // the counter had just been cleared or set
  logic       cleared;
  logic       broken;                                  // the range was empty. It starts again, so that one wrong count gives few messages
  int         least, most, least_next, most_next;
  int         here_least, here_most;                   // what the cycle that is judged allows by itself
  int         total;                                   // with those of this cycle

  // The cycle that is judged lies NEAR cycles back, so that the commands after it are known. Only differences are compared. So the step of the
  // counter from the largest number to 0 is a step like every other one, whatever number the counter began with
  assign total = sent[0] + int'(now);
  always_comb begin
    here_least = sent[2*NEAR-1] - counted[NEAR-1];
    here_most = total - counted[NEAR-1];
    least_next = least;
    most_next = most;
    if (fresh[NEAR-1] || broken || here_least - least > 0) least_next = here_least;
    if (fresh[NEAR-1] || broken || here_most - most < 0) most_next = here_most;
  end

  always_ff @(posedge clk)
    if (!rst_n) begin
      foreach (sent[k]) sent[k] <= 0;
      foreach (counted[k]) counted[k] <= 0;
      fresh <= '0; cleared <= 1'b0; broken <= 1'b0; least <= 0; most <= 0;
    end else if (started) begin
      for (int k = 1; k < 2 * NEAR; k++) sent[k] <= sent[k-1];
      for (int k = 1; k < NEAR; k++) counted[k] <= counted[k-1];
      sent[0] <= total; counted[0] <= set ? int'(set_to) : int'(count);
      cleared <= clear;
      fresh <= {fresh[NEAR-2:0], cleared || set};
      broken <= most_next - least_next < 0;
      least <= least_next; most <= most_next;
    end

  ap_count_near: assert property (@(posedge clk) started && rst_n |-> most_next - least_next >= 0)
    else $error("ap_count_near: the counter differs from the commands by more than those of 3 cycles before and after");
endmodule
