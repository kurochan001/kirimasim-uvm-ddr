// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// mc_bank and mc_limits with random limits and random commands that keep them. The model holds the slot of each last
// command, and the waits have to be exactly what the table of section 5.7 leaves.
module automatic tb;
  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  int checks = 0;

  function automatic int between(int low, int high);
    return $urandom_range(high, low);
  endfunction
  function automatic bit chance(int percent);
    return between(0, 99) < percent;
  endfunction

  localparam int NEVER = -100000;
  logic        run = 1'b0;
  logic [4:0]  trcd, trp, trtw;
  logic [5:0]  tras, tfaw, wr_to_pre, wr_to_rd_s, wr_to_rd_l;
  logic [3:0]  trtp, trrd_s, trrd_l, tccd_l;
  logic [6:0]  trc;
  logic [9:0]  trfc;

  // The bank gets every command of the bank group 0. The limits between banks also see the other group.
  logic        act = 1'b0, rd = 1'b0, wr = 1'b0, pre = 1'b0, act_bg = 1'b0, col_bg = 1'b0, refresh = 1'b0;
  logic [1:0]  act_phase = 2'd0, col_phase = 2'd0, pre_phase = 2'd0, refresh_phase = 2'd0;
  logic [15:0] act_row = '0, row;
  logic        open, b_act, b_rd, b_wr;
  logic [6:0]  act_wait;
  logic [4:0]  col_wait, wr_wait0, wr_wait1;
  logic [5:0]  pre_wait, act_wait0, act_wait1, rd_wait0, rd_wait1;
  logic [9:0]  refresh_wait;

  assign b_act = act && !act_bg;
  assign b_rd  = rd && !col_bg;
  assign b_wr  = wr && !col_bg;
  mc_bank u_bank (.clk, .rst_n, .run, .trcd, .trp, .tras, .trtp, .trc, .wr_to_pre, .act(b_act), .rd(b_rd), .wr(b_wr), .pre,
                  .phase(b_act ? act_phase : pre ? pre_phase : col_phase), .act_row, .open, .row, .act_wait, .col_wait, .pre_wait);
  mc_limits u_limits (.clk, .rst_n, .run, .trrd_s, .trrd_l, .tfaw, .tccd_l, .trtw, .wr_to_rd_s, .wr_to_rd_l, .trfc, .act, .act_bg, .act_phase,
                      .rd, .wr, .col_bg, .col_phase, .refresh, .refresh_phase, .act_wait0, .act_wait1, .rd_wait0, .rd_wait1, .wr_wait0, .wr_wait1, .refresh_wait);

  int       now = 0;                      // the slot of phase 0 of this cycle
  int       t_act [2], t_rd [2], t_wr [2], t_pre, t_refresh, acts [4], t_bank_act, met [string];
  bit       m_open;
  bit [15:0] m_row;

  function automatic void forget();
    foreach (acts[n]) acts[n] = NEVER;
    foreach (t_act[g]) begin t_act[g] = NEVER; t_rd[g] = NEVER; t_wr[g] = NEVER; end
    t_bank_act = NEVER; t_pre = NEVER; t_refresh = NEVER; m_open = 1'b0;
  endfunction
  // The slots from phase 0 of this cycle until the last of these ends
  function automatic int left(int ends [$]);
    int most = 0;
    foreach (ends[n]) if (ends[n] - now > most) most = ends[n] - now;
    return most;
  endfunction
  // A wait has to be what the last of its limits leaves. met counts the cases in which one limit alone asks for a wait that
  // ends inside this cycle, by the limit and by the phase in which it ends.
  function automatic void same(string name, int value, int ends [$]);
    int expected = left(ends), last = 0, asking = 0;
    checks++;
    if (value != expected) $error("%s: %0d in the slot %0d, expected %0d", name, value, now, expected);
    foreach (ends[n]) if (ends[n] - now == expected) begin last = n; asking++; end
    if (expected inside {[1:3]} && asking == 1) met[$sformatf("%s, limit %0d, phase %0d", name, last, expected)]++;
  endfunction
  // A phase that the wait allows, often the first one, or -1
  function automatic int phase_for(int need, bit [3:0] taken);
    for (int p = 0; p < 4; p++) if (p >= need && !taken[p] && (p == 3 || chance(70))) return p;
    return -1;
  endfunction

  task automatic choose_limits();
    trcd = 5'(between(4, 31)); trp = 5'(between(4, 31)); trtw = 5'(between(4, 31)); tras = 6'(between(16, 63)); tfaw = 6'(between(16, 63));
    trtp = 4'(between(4, 15)); trrd_s = 4'(between(4, 15)); trrd_l = 4'(between(4, 15)); tccd_l = 4'(between(4, 15));
    trc = 7'(between(20, 127)); trfc = 10'(between(64, 1023));
    wr_to_pre = 6'(between(21, 55)); wr_to_rd_s = 6'(between(14, 39)); wr_to_rd_l = 6'(between(14, 39));
  endtask

  initial begin
    choose_limits();
    forget();
    repeat (2) @(posedge clk);
    #1 rst_n = 1'b1;
    for (int round = 0; round < 60; round++) begin
      int hurry = between(20, 100);
      #1 run = 1'b0;
      {act, rd, wr, pre, refresh} = '0;
      choose_limits();
      forget();
      repeat (2) begin @(posedge clk); now += 4; end
      #1 run = 1'b1;
      for (int n = 0; n < 400; n++) begin
        int need, p;
        bit [3:0] taken = 4'd0;
        #1 {act, rd, wr, pre, refresh} = '0;
        #1;
        same("ACT0", 32'(act_wait0), '{t_act[0] + trrd_l, t_act[1] + trrd_s, acts[3] + tfaw});
        same("ACT1", 32'(act_wait1), '{t_act[1] + trrd_l, t_act[0] + trrd_s, acts[3] + tfaw});
        // The distance of 4 is what one command in each cycle and its phase leave
        same("RD0", 32'(rd_wait0), '{t_rd[0] + tccd_l, t_rd[1] + 4, t_wr[0] + wr_to_rd_l, t_wr[1] + wr_to_rd_s});
        same("RD1", 32'(rd_wait1), '{t_rd[1] + tccd_l, t_rd[0] + 4, t_wr[1] + wr_to_rd_l, t_wr[0] + wr_to_rd_s});
        same("WR0", 32'(wr_wait0), '{t_wr[0] + tccd_l, t_wr[1] + 4, t_rd[0] + trtw, t_rd[1] + trtw});
        same("WR1", 32'(wr_wait1), '{t_wr[1] + tccd_l, t_wr[0] + 4, t_rd[0] + trtw, t_rd[1] + trtw});
        same("REFRESH", 32'(refresh_wait), '{t_refresh + trfc});
        same("BANK_ACT", 32'(act_wait), '{t_bank_act + trc, t_pre + trp});
        if (m_open) same("BANK_COL", 32'(col_wait), '{t_bank_act + trcd});
        if (m_open) same("BANK_PRE", 32'(pre_wait), '{t_bank_act + tras, t_rd[0] + trtp, t_wr[0] + wr_to_pre});
        checks++;
        if (open !== m_open || m_open && row !== m_row) $error("OPEN: %b with the row %h, expected %b with %h", open, row, m_open, m_row);
        if (chance(hurry)) begin
          // An ACTIVATE. The other group stands for all its banks, which this bench does not follow.
          bit group = chance(60);
          need = left('{group ? t_act[1] + trrd_l : t_act[0] + trrd_l, group ? t_act[0] + trrd_s : t_act[1] + trrd_s, acts[3] + tfaw, t_refresh + trfc,
                        group ? NEVER : t_bank_act + trc, group ? NEVER : t_pre + trp});
          p = phase_for(need, taken);
          if (p >= 0 && (group || !m_open)) begin
            act = 1'b1; act_bg = group; act_phase = 2'(p); act_row = 16'($urandom); taken[p] = 1'b1;
            t_act[group] = now + p;
            acts = '{now + p, acts[0], acts[1], acts[2]};
            if (!group) t_bank_act = now + p;
          end
          // A READ or a WRITE
          group = chance(50);
          if (group || m_open && !b_act) begin
            bit write = chance(40);
            need = write ? left('{t_wr[group] + tccd_l, t_wr[!group] + 4, t_rd[0] + trtw, t_rd[1] + trtw, t_refresh + trfc})
                         : left('{t_rd[group] + tccd_l, t_rd[!group] + 4, t_wr[group] + wr_to_rd_l, t_wr[!group] + wr_to_rd_s, t_refresh + trfc});
            if (!group) need = need > left('{t_bank_act + trcd}) ? need : left('{t_bank_act + trcd});
            p = phase_for(need, taken);
            if (p >= 0) begin
              rd = !write; wr = write; col_bg = group; col_phase = 2'(p); taken[p] = 1'b1;
              if (write) t_wr[group] = now + p; else t_rd[group] = now + p;
            end
          end
          // A PRECHARGE of the bank
          if (m_open && !b_act && !b_rd && !b_wr && chance(30)) begin
            p = phase_for(left('{t_bank_act + tras, t_rd[0] + trtp, t_wr[0] + wr_to_pre}), taken);
            if (p >= 0) begin pre = 1'b1; pre_phase = 2'(p); t_pre = now + p; end
          end
          // A REFRESH, seldom, and alone
          if (taken == 0 && !pre && !m_open && chance(4)) begin
            p = phase_for(left('{t_refresh + trfc}), 4'd0);
            if (p >= 0) begin refresh = 1'b1; refresh_phase = 2'(p); t_refresh = now + p; end
          end
        end
        @(posedge clk);
        if (b_act) begin m_open = 1'b1; m_row = act_row; end
        if (pre) m_open = 1'b0;
        now += 4;
      end
    end
    checks++;
    // 3 + 3 for ACTIVATE, 4 x 4 for READ and WRITE, 1 for REFRESH, and 2 + 1 + 3 for the bank, each in 3 phases
    if (met.size() != 87) $error("COVER: only %0d of 87 cases of a limit and a phase", met.size());
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
