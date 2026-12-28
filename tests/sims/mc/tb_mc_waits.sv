// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// mc_bank and mc_limits with random limits and random commands that keep them. The model holds the slot of each last
// command, and the waits have to be exactly what the table of section 5.7 leaves. In a pause without commands the waits run
// on, and the limits may change. What the commands before the change ask for keeps the limits of before.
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
  int       t_act [2], t_rd [2], t_wr [2], t_pre, t_refresh, t_bank_act, met [string];
  int       window [4];                   // the ends of TFAW of the last four ACTIVATE commands
  int       old_act [2], old_rd [2], old_wr [2];   // where the waits end that commands before the last change ask for
  bit       m_open;
  bit [15:0] m_row;

  function automatic void forget();
    foreach (t_act[g]) begin t_act[g] = NEVER; t_rd[g] = NEVER; t_wr[g] = NEVER; end
    t_bank_act = NEVER; t_pre = NEVER; t_refresh = NEVER;
  endfunction
  // The slots from phase 0 of this cycle until the last of these ends
  function automatic int left(int ends [$]);
    int most = 0;
    foreach (ends[n]) if (ends[n] - now > most) most = ends[n] - now;
    return most;
  endfunction
  // The ends of the limits between the banks. The distance of 4 is what one command in each cycle and its phase leave.
  typedef int ends_t [$];
  function automatic ends_t act_ends(int g);
    return '{t_act[g] + trrd_l, t_act[!g] + trrd_s, window[3], old_act[g]};
  endfunction
  function automatic ends_t rd_ends(int g);
    return '{t_rd[g] + tccd_l, t_rd[!g] + 4, t_wr[g] + wr_to_rd_l, t_wr[!g] + wr_to_rd_s, old_rd[g]};
  endfunction
  function automatic ends_t wr_ends(int g);
    return '{t_wr[g] + tccd_l, t_wr[!g] + 4, t_rd[0] + trtw, t_rd[1] + trtw, old_wr[g]};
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

  // The waits of this cycle, before its commands
  task automatic look();
    for (int g = 0; g < 2; g++) begin
      same($sformatf("ACT%0d", g), 32'(g == 0 ? act_wait0 : act_wait1), act_ends(g));
      same($sformatf("RD%0d", g), 32'(g == 0 ? rd_wait0 : rd_wait1), rd_ends(g));
      same($sformatf("WR%0d", g), 32'(g == 0 ? wr_wait0 : wr_wait1), wr_ends(g));
    end
    same("REFRESH", 32'(refresh_wait), '{t_refresh + trfc});
    same("BANK_ACT", 32'(act_wait), '{t_bank_act + trc, t_pre + trp});
    if (m_open) same("BANK_COL", 32'(col_wait), '{t_bank_act + trcd});
    if (m_open) same("BANK_PRE", 32'(pre_wait), '{t_bank_act + tras, t_rd[0] + trtp, t_wr[0] + wr_to_pre});
    checks++;
    if (open !== m_open || m_open && row !== m_row) $error("OPEN: %b with the row %h, expected %b with %h", open, row, m_open, m_row);
  endtask

  // Some cycles without a command, as between a disable and an enable. The bank and the REFRESH have come to rest before.
  task automatic pause();
    int cycles = between(1, 6), change = chance(70) ? between(1, cycles) : 0;
    run = 1'b0;
    for (int n = 1; n <= cycles; n++) begin
      if (n == change) begin
        int act_end [2], rd_end [2], wr_end [2];
        for (int g = 0; g < 2; g++) begin act_end[g] = now + left(act_ends(g)); rd_end[g] = now + left(rd_ends(g)); wr_end[g] = now + left(wr_ends(g)); end
        old_act = act_end; old_rd = rd_end; old_wr = wr_end;
        choose_limits();
        forget();
      end
      #1 look();
      @(posedge clk);
      now += 4;
      #1;
    end
    run = 1'b1;
  endtask

  // Three ACTIVATE commands, a pause with a change of TFAW, and the fourth one. The first of them holds the port back with its
  // own TFAW, whatever the change and the TRRD_L of the fourth one say.
  task automatic one_cycle(bit activate = 1'b0, bit group = 1'b0, int p = 0);
    #1 look();
    if (activate) begin
      act = 1'b1; act_bg = group; act_phase = 2'(p); act_row = 16'($urandom);
      t_act[group] = now + p;
      window = '{now + p + tfaw, window[0], window[1], window[2]};
      if (!group) t_bank_act = now + p;
    end
    @(posedge clk);
    if (b_act) begin m_open = 1'b1; m_row = act_row; end
    now += 4;
    #1 act = 1'b0;
  endtask
  task automatic window_over_change(int first, int second, int stop, int p);
    rst_n = 1'b0;
    @(posedge clk) #1 rst_n = 1'b1;
    now += 4;
    forget();
    foreach (window[n]) window[n] = NEVER;
    foreach (old_act[g]) begin old_act[g] = NEVER; old_rd[g] = NEVER; old_wr[g] = NEVER; end
    m_open = 1'b0;
    choose_limits();
    run = 1'b1; tfaw = 6'(first); trrd_s = 4'd4; trrd_l = 4'd4;
    repeat (3) one_cycle(1'b1, 1'b1);
    run = 1'b0; tfaw = 6'(second); trrd_l = 4'd15;
    forget();                        // the last TRRD of 4 ends with this cycle
    repeat (stop) one_cycle();
    run = 1'b1;
    one_cycle(1'b1, 1'b0, p);
    repeat (14) one_cycle();
  endtask

  initial begin
    choose_limits();
    forget();
    foreach (window[n]) window[n] = NEVER;
    foreach (old_act[g]) begin old_act[g] = NEVER; old_rd[g] = NEVER; old_wr[g] = NEVER; end
    repeat (2) @(posedge clk);
    for (int first = 16; first < 64; first++) for (int second = 16; second < 64; second += 47) for (int stop = 1; stop < 7; stop++) for (int p = 0; p < 4; p++)
      window_over_change(first, second, stop, p);
    met.delete();
    rst_n = 1'b0;
    forget();
    foreach (window[n]) window[n] = NEVER;
    foreach (old_act[g]) old_act[g] = NEVER;
    m_open = 1'b0;
    @(posedge clk) #1 rst_n = 1'b1;
    run = 1'b1;
    for (int round = 0; round < 240; round++) begin
      int hurry = between(20, 100), length = between(20, 180);
      bit last;
      for (int n = 0; ; n++) begin
        int need, p;
        bit [3:0] taken = 4'd0;
        #1 {act, rd, wr, pre, refresh} = '0;
        last = n >= length;                      // the bank opens no more, and the pause begins when it has come to rest
        if (last && !m_open && left('{t_bank_act + trc, t_pre + trp, t_refresh + trfc}) == 0) break;
        #1 look();
        if (chance(hurry)) begin
          // An ACTIVATE. The other group stands for all its banks, which this bench does not follow.
          bit group = chance(60);
          need = left({act_ends(32'(group)), t_refresh + trfc, group ? NEVER : t_bank_act + trc, group ? NEVER : t_pre + trp});
          p = phase_for(need, taken);
          if (p >= 0 && (group || !m_open && !last)) begin
            act = 1'b1; act_bg = group; act_phase = 2'(p); act_row = 16'($urandom); taken[p] = 1'b1;
            t_act[group] = now + p;
            window = '{now + p + tfaw, window[0], window[1], window[2]};
            if (!group) t_bank_act = now + p;
          end
          // A READ or a WRITE
          group = chance(50);
          if (group || m_open && !b_act) begin
            bit write = chance(40);
            need = write ? left({wr_ends(32'(group)), t_refresh + trfc}) : left({rd_ends(32'(group)), t_refresh + trfc});
            if (!group) need = need > left('{t_bank_act + trcd}) ? need : left('{t_bank_act + trcd});
            p = phase_for(need, taken);
            if (p >= 0) begin
              rd = !write; wr = write; col_bg = group; col_phase = 2'(p); taken[p] = 1'b1;
              if (write) t_wr[group] = now + p; else t_rd[group] = now + p;
            end
          end
          // A PRECHARGE of the bank
          if (m_open && !b_act && !b_rd && !b_wr && chance(last ? 100 : 30)) begin
            p = phase_for(left('{t_bank_act + tras, t_rd[0] + trtp, t_wr[0] + wr_to_pre}), taken);
            if (p >= 0) begin pre = 1'b1; pre_phase = 2'(p); t_pre = now + p; end
          end
          // A REFRESH, seldom, and alone
          if (taken == 0 && !pre && !m_open && !last && chance(4)) begin
            p = phase_for(left('{t_refresh + trfc}), 4'd0);
            if (p >= 0) begin refresh = 1'b1; refresh_phase = 2'(p); t_refresh = now + p; end
          end
        end
        @(posedge clk);
        if (b_act) begin m_open = 1'b1; m_row = act_row; end
        if (pre) m_open = 1'b0;
        now += 4;
      end
      pause();
    end
    checks++;
    // 4 + 4 for ACTIVATE, 4 x 5 for READ and WRITE, 1 for REFRESH, and 2 + 1 + 3 for the bank, each in 3 phases. The last one of
    // each wait between the banks is a limit from before a change.
    if (met.size() != 105) $error("COVER: only %0d of 105 cases of a limit and a phase", met.size());
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
