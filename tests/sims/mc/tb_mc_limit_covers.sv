// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The covers of mc_limits and mc_bank count a limit only when it is the one that holds the command back. tests/sims/limit_covers.py
// writes the commands, and computes from their history which cover has to count in each cycle.

module tb;
  logic clk = 1'b0;
  always #5 clk = ~clk;

  int hits;

  // mc_limits --------------------------------------------------------------------------------------
  logic        l_rst_n = 1'b0, l_run = 1'b0;
  logic        l_act, l_rd, l_wr, l_refresh, l_bg;
  logic [1:0]  l_phase;
  logic [3:0]  trrd_s, trrd_l, tccd_l;
  logic [4:0]  trtw, wr_wait0, wr_wait1;
  logic [5:0]  tfaw, wr_to_rd_s, wr_to_rd_l, act_wait0, act_wait1, rd_wait0, rd_wait1;
  logic [9:0]  trfc, refresh_wait;
  logic [8:0]  l_seen;
  int          l_wanted, l_cycle;
  bit          l_done;

  mc_limits u_limits (
    .clk, .rst_n(l_rst_n), .run(l_run), .trrd_s, .trrd_l, .tfaw, .tccd_l, .trtw, .wr_to_rd_s, .wr_to_rd_l, .trfc,
    .act(l_act), .act_bg(l_bg), .act_phase(l_phase), .rd(l_rd), .wr(l_wr), .col_bg(l_bg), .col_phase(l_phase), .refresh(l_refresh), .refresh_phase(l_phase),
    .act_wait0, .act_wait1, .rd_wait0, .rd_wait1, .wr_wait0, .wr_wait1, .refresh_wait
  );

  // In the order of LIMITS in limit_covers.py
  assign l_seen = {u_limits.twtr_l_met, u_limits.twtr_s_met, u_limits.trtw_met, u_limits.tccd_l_met, u_limits.tccd_s_met,
                   u_limits.trfc_met, u_limits.tfaw_met, u_limits.trrd_l_met, u_limits.trrd_s_met} & {9{u_limits.counts && l_rst_n}};

  initial begin
    string name;
    int    file;
    void'($value$plusargs("limits=%s", name));
    file = $fopen(name, "r");
    if (file == 0) $fatal(1, "no commands for mc_limits");
    while (!$feof(file)) begin
      @(negedge clk);
      if ($fscanf(file, "%d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d\n", l_rst_n, l_run, trrd_s, trrd_l, tfaw, tccd_l, trtw, wr_to_rd_s, wr_to_rd_l, trfc,
                  l_act, l_rd, l_wr, l_refresh, l_bg, l_phase, l_wanted) != 17) $fatal(1, "a line for mc_limits is not whole");
      @(posedge clk);
      if (l_seen != (l_wanted == 0 ? 9'd0 : 9'd1 << (l_wanted - 1)))
        $error("LIMIT_COVER: cycle %0d: the covers of mc_limits that count are %b, and the limit that holds the command back has the number %0d", l_cycle, l_seen, l_wanted);
      if (l_wanted != 0) hits++;
      l_cycle++;
    end
    // No command stays at the ports while the other block goes on
    @(negedge clk);
    {l_rst_n, l_run, l_act, l_rd, l_wr, l_refresh} = 6'd0;
    repeat (2) @(negedge clk);
    l_done = 1'b1;
  end

  // mc_bank ----------------------------------------------------------------------------------------
  logic        b_rst_n = 1'b0, b_run = 1'b0;
  logic        b_act, b_rd, b_wr, b_pre, b_open;
  logic [1:0]  b_phase;
  logic [3:0]  trtp;
  logic [4:0]  trcd, trp, col_wait;
  logic [5:0]  tras, wr_to_pre, pre_wait, b_seen;
  logic [6:0]  trc, act_wait;
  logic [15:0] b_row;
  int          b_wanted, b_cycle;
  bit          b_done;

  mc_bank u_bank (
    .clk, .rst_n(b_rst_n), .run(b_run), .trcd, .trp, .tras, .trtp, .trc, .wr_to_pre, .act(b_act), .rd(b_rd), .wr(b_wr), .pre(b_pre), .phase(b_phase),
    .act_row(16'd5), .open(b_open), .row(b_row), .act_wait, .col_wait, .pre_wait
  );

  // In the order of BANK in limit_covers.py
  assign b_seen = {u_bank.twr_met, u_bank.trtp_met, u_bank.tras_met, u_bank.trp_met, u_bank.trc_met, u_bank.trcd_met} & {6{u_bank.counts && b_rst_n}};

  initial begin
    string name;
    int    file;
    void'($value$plusargs("bank=%s", name));
    file = $fopen(name, "r");
    if (file == 0) $fatal(1, "no commands for mc_bank");
    while (!$feof(file)) begin
      @(negedge clk);
      if ($fscanf(file, "%d %d %d %d %d %d %d %d %d %d %d %d %d %d\n", b_rst_n, b_run, trcd, trp, tras, trtp, trc, wr_to_pre, b_act, b_rd, b_wr, b_pre, b_phase, b_wanted) != 14)
        $fatal(1, "a line for mc_bank is not whole");
      @(posedge clk);
      if (b_seen != (b_wanted == 0 ? 6'd0 : 6'd1 << (b_wanted - 1)))
        $error("LIMIT_COVER: cycle %0d: the covers of mc_bank that count are %b, and the limit that holds the command back has the number %0d", b_cycle, b_seen, b_wanted);
      if (b_wanted != 0) hits++;
      b_cycle++;
    end
    @(negedge clk);
    {b_rst_n, b_run, b_act, b_rd, b_wr, b_pre} = 6'd0;
    repeat (2) @(negedge clk);
    b_done = 1'b1;
  end

  initial begin
    wait (l_done && b_done);
    @(negedge clk);
    $display("CHECKS %0d", hits);
    $finish;
  end
endmodule
