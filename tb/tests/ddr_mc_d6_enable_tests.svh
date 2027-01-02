// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The items of the priorities 2 and 3 for the disable, the commands of software, the reset and the wrap of the counters (chapter 3 and
// the sections 5.1, 5.2, 5.8 and 5.10). STATUS is read in every second cycle here, because the C driver looks at it more rarely.

// EN-04: new bursts begin at both address channels in each cycle from 3 before to 3 after the edge of a disable, and VALID stays at 1. Section
// 5.1 lets the block take an address in the first cycle after the edge, and in no later one. What it has taken it serves.
class t_late_address extends ddr_mc_step_test;
  localparam int EACH = 7;                             // bursts in each direction. The block takes 8
  protected int  disabled_at = -1, first_valid[2] = '{-1, -1}, after_edge[2], too_late, in_time, held;
  protected int  start = LATER;

  `uvm_component_utils(t_late_address)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = 3000;
  endfunction

  protected virtual function void look(ddr_mc_ports_t p);
    bit [1:0] valid = {p.awvalid, p.arvalid}, taken_ = {p.awvalid && p.awready, p.arvalid && p.arready};
    if (p.psel && p.penable && p.pready && p.pwrite && !p.pslverr && p.paddr == R_CTRL) disabled_at = p.pwdata[0] ? -1 : cycle;
    foreach (first_valid[k]) begin
      if (valid[k] && first_valid[k] < 0) first_valid[k] = cycle;
      if (disabled_at < 0 || cycle == disabled_at) continue;
      if (valid[k] && cycle <= disabled_at + 2) held++;
      if (taken_[k] && cycle == disabled_at + 1) after_edge[k]++;
      if (taken_[k] && cycle > disabled_at + 1) too_late++;
    end
  endfunction

  virtual task body();
    int steps[7] = '{-3, -2, -1, 0, 1, 2, 3}, seen = 0;
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    goals.need("both addresses came first in each cycle from 3 before to 3 after the edge of the disable");
    goals.need("both VALID were 1 in the first two cycles after the edge"); goals.need("bursts from before the edge were served after it");
    fork watch_cycles(); join_none
    start_dram();
    for (int n = 0; n < 2 * EACH; n++) void'(fill.add(1'b1, n, 32'h1_0000 + 32'h40 * n, 2));
    run_axi(fill);
    steps.shuffle();
    foreach (steps[s]) begin
      int got = 99;
      for (int tries = 0; tries < TRIES && got != steps[s]; tries++) round(steps[s], got);
      if (got == steps[s]) seen++;
    end
    if (too_late != 0) `uvm_error("LATE_ADDRESS", $sformatf("%0d address handshakes came in the second cycle after the edge or later", too_late))
    `uvm_info("LATE_ADDRESS", $sformatf("in the first cycle after the edge the block took %0d addresses of reads and %0d of writes", after_edge[0], after_edge[1]), UVM_LOW)
    goals.hit("both addresses came first in each cycle from 3 before to 3 after the edge of the disable", seen == 7);
    goals.hit("both VALID were 1 in the first two cycles after the edge", held >= 4 * 5);
    goals.hit("bursts from before the edge were served after it", in_time >= 3);
  endtask

  // `got`: the cycles from the last one before the edge to the first one with VALID at 1
  protected task round(int distance, output int got);
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    bit             refused;
    bit [31:0]      value;
    int             served = 0, open = 0;
    for (int n = 0; n < EACH; n++) begin
      axi4_mgr_item r = list.add(1'b0, n, 32'h1_0000 + 32'h40 * n, 2), w = list.add(1'b1, n, 32'h1_0000 + 32'h40 * (EACH + n), 2);
      if (n == 0) begin r.address_wait = LATER; w.address_wait = LATER; end
    end
    first_valid = '{-1, -1};
    fork run_axi(list); join_none
    raw_access(1'b1, R_CTRL, 32'h0, 4'hf, refused, value, start - distance);
    clk_rst.wait_cycles(5);                            // an address at a distance of 3 has come by then
    if (first_valid[0] != first_valid[1] || first_valid[0] < 0) `uvm_error("STEP", $sformatf("the addresses came in the cycles %0d and %0d", first_valid[0], first_valid[1]))
    got = first_valid[0] - disabled_at;
    start += got - distance;
    if (start < 5) start = 5;
    wait_idle();
    // Each burst with a handshake has its answer now, and no other one
    foreach (list.items[n]) if (list.items[n].completed()) served++;
    env.scoreboard.outstanding(open, value);
    if (served != handshakes(list) || open + int'(value) != 0) `uvm_error("LATE_SERVED", $sformatf("%0d bursts have their answer, and %0d addresses were taken", served, handshakes(list)))
    if (got < 0 && served > 0) in_time++;
    if (served < 2 * EACH && !(cfg.probe.now.arvalid && cfg.probe.now.awvalid)) `uvm_error("STEP", "a burst that the block has not taken is no longer offered")
    clk_rst.wait_cycles(20);
    resume_block();
    foreach (list.items[n]) begin list.items[n].wait_end(); if (!list.items[n].completed()) `uvm_error("LATE_SERVED", {"after the next enable: ", list.items[n].convert2string()}) end
    wait_idle();
  endtask

  // The bursts of the list whose address is no longer at the interface. The list goes out in its order, in each direction
  protected function int handshakes(ddr_mc_list_seq list);
    handshakes = 0;
    foreach (list.items[n]) if (list.items[n].address_cycle != 0) handshakes++;
  endfunction
endclass

// What EN-05 and EN-08 share: an account of the commands at the PHY interface with the limits of the registers, and a judgement of the end of
// the work after a disable (5.1#4 to 5.1#14).
virtual class ddr_mc_end_test extends ddr_mc_step_test;
  protected limits_t  limits;                          // what TIM0 to TIM3 and LAT have
  protected int       interval;                        // REFRESH.TREFI
  protected int       disabled_at = -1;
  protected int       act_end, pre_end, ref_end;       // the first slot after TRC, TRP and TRFC of the last such command
  protected int       answered, column_at;             // the last beat or response on AXI, and the last READ or WRITE
  protected int       columns;                         // since the disable
  protected int       refreshes_after;
  protected int       debt_before;                     // STATUS.REF_DEBT in the last read before the disable
  protected int       busy_last, idle_first;           // of the reads of STATUS after it
  protected bit [7:0] open, open_at_end;               // the banks now, and after the last READ or WRITE

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  protected virtual function void look(ddr_mc_ports_t p);
    if (!p.rst_n) begin open = '0; disabled_at = -1; return; end
    if (p.rvalid && p.rready || p.bvalid && p.bready) answered = cycle;
    if (p.phy_cs_n !== 4'hf) for (int phase = 0; phase < 4; phase++) begin
      command_t c = command_in(p, phase);
      int       slot = 4 * cycle + phase;
      case (c.kind)
        ddr_pkg::ACTIVATE:      begin open[{c.group, c.bank}] = 1'b1; act_end = slot + limits.trc; end
        ddr_pkg::PRECHARGE:     begin open[{c.group, c.bank}] = 1'b0; pre_end = slot + limits.trp; end
        ddr_pkg::PRECHARGE_ALL: begin open = '0; pre_end = slot + limits.trp; end
        ddr_pkg::REFRESH:       begin ref_end = slot + limits.trfc; if (disabled_at >= 0) refreshes_after++; end
        ddr_pkg::READ, ddr_pkg::WRITE: begin column_at = cycle; open_at_end = open; if (disabled_at >= 0) columns++; end
        default: ;
      endcase
    end
    if (!(p.psel && p.penable && p.pready && !p.pslverr)) return;
    if (p.pwrite && p.paddr == R_CTRL) begin
      disabled_at = p.pwdata[0] ? -1 : cycle;
      if (!p.pwdata[0]) begin debt_before = read_debt.size() > 0 ? read_debt[$] : 0; columns = 0; refreshes_after = 0; busy_last = -1; idle_first = -1; open_at_end = open; end
    end
    if (!p.pwrite && p.paddr == R_STATUS && disabled_at >= 0)
      if (p.prdata[0]) busy_last = cycle; else if (idle_first < 0) idle_first = cycle;
  endfunction

  protected function int most(int a, int b);
    return a > b ? a : b;
  endfunction

  protected task put_limits(limits_t l);
    write_limits(l);
    limits = l;
  endtask

  // The end of the work. CTRL.ENABLE is 0, and STATUS is read in every second cycle from now on, until STATUS.BUSY is 0.
  protected task judge_end(string what);
    int  served, last_slot, free, due, slack;
    wait_idle();
    clk_rst.wait_cycles(1);
    served = most(disabled_at, most(answered, column_at));
    last_slot = most(act_end, most(pre_end, ref_end));
    free = most(served + 1, (last_slot + 3) / 4);                                // the first cycle in which nothing is left
    if (open != 0) `uvm_error("END_OPEN", $sformatf("%0s: STATUS.BUSY is 0 with the open banks %b", what, open))
    if (4 * idle_first + 3 < last_slot) `uvm_error("END_EARLY", $sformatf("%0s: STATUS.BUSY is 0 in cycle %0d, and TRC, TRP or TRFC ends in slot %0d", what, idle_first, last_slot))
    // The reads see every second cycle, so one cycle more than the 4 of 5.1#14
    if (idle_first > free + 5) `uvm_error("END_LATE", $sformatf("%0s: STATUS.BUSY is 1 in cycle %0d, and nothing is left from cycle %0d on", what, busy_last, free))
    // Every interval that ended by the time of the last request has its REFRESH. One that ended just then may count or not (5.1#6)
    due = (served - enabled_at - 1) / interval;
    slack = (served - enabled_at - 1) % interval;
    if (refreshed.size() != due && !(slack < 4 && refreshed.size() == due - 1) && !(slack >= interval - 4 && refreshed.size() == due + 1))
      `uvm_error("END_DEBT", $sformatf("%0s: %0d REFRESH commands for %0d intervals", what, refreshed.size(), due))
    // The gap between two REFRESH commands, and from the enable to the first one (5.8#10)
    foreach (refreshed[n])
      if (refreshed[n] - (n == 0 ? enabled_at : refreshed[n-1]) >= 9 * interval) `uvm_error("END_GAP", $sformatf("%0s: a gap of %0d cycles before the REFRESH %0d", what, refreshed[n] - (n == 0 ? enabled_at : refreshed[n-1]), n))
    `uvm_info("END", $sformatf("%0s: enabled in cycle %0d, disabled in %0d, served in %0d, idle in %0d, %0d REFRESH commands, %0d after the disable, the banks %b open", what, enabled_at,
      disabled_at, served, idle_first, refreshed.size(), refreshes_after, open_at_end), UVM_LOW)
    clk_rst.wait_cycles(1);
    begin
      bit        refused;
      bit [31:0] value;
      raw_access(1'b0, R_INT_STATUS, 0, 4'hf, refused, value, 1);
      if (!value[2]) `uvm_error("END_IDLE", $sformatf("%0s: INT_STATUS.IDLE is 0 after the end of the work", what))
    end
  endtask
endclass

// EN-05: a disable with a debt of 0, 1, 4 and 7, each with all banks open, with one and with none, after a long rest, and with TRC as the last
// limit. Requests that wait let the debt grow: each needs another row of its bank. Without open banks a TRFC longer than the interval does so.
class t_end_of_work extends ddr_mc_end_test;
  protected int                debts[4] = '{0, 1, 4, 7};
  protected bit [2:0]          seen[4];                // by debt: none, one, all banks open
  protected ddr_mc_traffic_seq stream;

  `uvm_component_utils(t_end_of_work)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = 320; settings.postpone = 7;
  endfunction

  virtual task body();
    int       order[12];
    bit [3:0] all;
    goals.need("a disable came with a debt of 0, 1, 4 and 7, each with all banks open, with one and with none"); goals.need("TRC ran after TRP had ended");
    goals.need("an idle block was busy for at least one cycle after a disable");
    limits = device_limits(1600); interval = settings.trefi;
    fork watch_cycles(); join_none
    start_dram();
    fill();
    disable_block();
    enable_again();
    foreach (order[n]) order[n] = n;
    order.shuffle();
    foreach (order[n]) if (order[n] % 3 == 0) without_banks(order[n] / 3); else with_banks(order[n] / 3, order[n] % 3 == 2);
    foreach (seen[n]) all[n] = seen[n] == '1;
    foreach (seen[n]) `uvm_info("END_SEEN", $sformatf("debt %0d: with all banks open %b, with one %b, with none %b", debts[n], seen[n][2], seen[n][1], seen[n][0]), UVM_LOW)
    goals.hit("a disable came with a debt of 0, 1, 4 and 7, each with all banks open, with one and with none", all == '1);
    trc_last();
    after_a_rest();
  endtask

  // The next enable starts the account anew
  protected task enable_again();
    expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");
    resume_block();
    expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");
  endtask

  // Four rows of the bank 0 and one of each other bank. The map 1 takes the bank from the address bits 4, 12 and 13
  protected function addr_t place(int bank, int row);
    return addr_t'(32'h0040_0000) + addr_t'(row) * 32'h4000 + addr_t'(bank / 4) * 32'h10 + addr_t'(bank % 4) * 32'h1000;
  endfunction

  protected task fill();
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    for (int row = 0; row < 4; row++) for (int bank = 0; bank < 8; bank++) if (row == 0 || bank == 0) void'(list.add(1'b1, bank, place(bank, row), 2));
    run_axi(list);
  endtask

  // The debt that the disable finds, from the last read of STATUS before it. `banks`: 0 none, 1 one, 2 all
  protected function void note(int which, int banks, int debt);
    if (debt != debts[which] || refreshes_after < debt) return;
    if ($countones(open_at_end) == (banks == 0 ? 0 : banks == 1 ? 1 : 8) && (columns == 0) == (banks == 0)) seen[which][banks] = 1'b1;
  endfunction

  protected task with_banks(int which, bit all);
    bit        refused;
    bit [31:0] value;
    for (int tries = 0; tries < 3 && !seen[which][1 + int'(all)]; tries++) begin
      stream = ddr_mc_traffic_seq::type_id::create("stream");
      stream.count = 1_000_000; stream.longest = 2; stream.longs = 0; stream.late_address = 0; stream.late_data = 0; stream.unaligned = 0; stream.patch_bytes = 16;
      stream.filled = 1'b1;
      // The four rows of the bank 0 keep a request waiting all the time. The other banks have one row each, which stays open
      repeat (all ? 6 : 1) for (int row = 0; row < 4; row++) stream.patches.push_back(place(0, row));
      if (all) for (int bank = 1; bank < 8; bank++) stream.patches.push_back(place(bank, 0));
      if (all) begin                                   // the other banks open first, long before the first interval ends
        ddr_mc_list_seq first = ddr_mc_list_seq::type_id::create("first");
        for (int bank = 1; bank < 8; bank++) void'(first.add(1'b0, bank, place(bank, 0), 2));
        run_axi(first);
      end
      fork run_axi(stream); join_none
      while ($countones(open) != (all ? 8 : 1)) clk_rst.wait_cycles(1);
      // The debt only grows here, up to POSTPONE. Past the wanted one there is nothing to wait for
      repeat (longest_wait) begin
        raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, 0);
        if (int'(value[7:4]) >= debts[which]) break;
      end
      raw_access(1'b1, R_CTRL, 32'h0, 4'hf, refused, value, 0);
      stream.stop_here();
      judge_end($sformatf("a debt of %0d with %0s", debts[which], all ? "all banks open" : "one bank open"));
      note(which, 1 + int'(all), debt_before);
      // Bursts that the block had not taken go on after the enable
      enable_again();
      foreach (stream.sent[n]) stream.sent[n].wait_end();
      wait_served();
      restart();
    end
  endtask

  // The interval is 64 cycles and TRFC 256, so the debt grows by 3 with each REFRESH, and no bank is open
  protected task without_banks(int which);
    limits_t   slow = device_limits(1600);
    bit        refused;
    bit [31:0] value;
    slow.trfc = 1023;
    for (int tries = 0; tries < 3 && !seen[which][0]; tries++) begin
      disable_block();
      put_limits(slow);
      expect_write(R_REFRESH, 32'h7_0040, 1'b0, "a short interval");
      interval = 64;
      expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");
      raw_access(1'b1, R_CTRL, 32'h1, 4'hf, refused, value, 0);
      if (debts[which] > 0) begin
        while (refreshed.size() == 0) clk_rst.wait_cycles(1);                    // the first interval is paid at once
        repeat (longest_wait) begin
          raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, 0);
          if (int'(value[7:4]) == debts[which]) break;
        end
      end else raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, 0);
      raw_access(1'b1, R_CTRL, 32'h0, 4'hf, refused, value, 0);
      judge_end($sformatf("a debt of %0d without open banks", debts[which]));
      note(which, 0, debt_before);
      put_limits(device_limits(1600));
      expect_write(R_REFRESH, 32'h7_0000 | 32'(settings.trefi), 1'b0, "the interval of the device");
      interval = settings.trefi;
      enable_again();
    end
  endtask

  // A new enable, so that each part begins with a debt of 0
  protected task restart();
    disable_block();
    enable_again();
  endtask

  // A read of a closed bank, and the disable right after its READ. TRC is 127 slots, far more than TRAS and TRP
  protected task trc_last();
    limits_t        l = device_limits(1600);
    ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
    bit             refused;
    bit [31:0]      value;
    l.trc = 127;
    disable_block();
    put_limits(l);
    enable_again();
    void'(one.add(1'b0, 1, place(3, 0), 2));
    fork run_axi(one); join_none
    column_at = -1;
    while (column_at < 0) clk_rst.wait_cycles(1);
    raw_access(1'b1, R_CTRL, 32'h0, 4'hf, refused, value, 0);
    judge_end("a disable right after a READ");
    goals.hit("TRC ran after TRP had ended", act_end > pre_end + 4 && act_end > ref_end && 4 * answered < act_end);
    put_limits(device_limits(1600));
    enable_again();
  endtask

  protected task after_a_rest();
    bit        refused;
    bit [31:0] before_, after_;
    clk_rst.wait_cycles(4 * interval);
    while ((cycle - enabled_at) % interval != interval / 2) clk_rst.wait_cycles(1);
    raw_access(1'b0, R_STAT_CYCLES, 0, 4'hf, refused, before_, 0);
    raw_access(1'b1, R_CTRL, 32'h0, 4'hf, refused, after_, 0);
    judge_end("a disable after a long rest");
    raw_access(1'b0, R_STAT_CYCLES, 0, 4'hf, refused, after_, 0);
    if (columns + refreshes_after != 0) `uvm_error("TEST", "the block had work at the disable after a long rest")
    if (after_ == before_) `uvm_error("END_BUSY", "STATUS.BUSY was 1 in no cycle after the disable")
    goals.hit("an idle block was busy for at least one cycle after a disable", after_ > before_);
    enable_again();
  endtask
endclass

// EN-08: the block is disabled while a write burst of 256 beats has given one beat, and while RREADY is 0 for a read burst of 256 beats. After more
// than 10 intervals the manager goes on.
class t_slow_manager extends ddr_mc_end_test;
  protected int beats;                                 // handshakes of W and R since the last enable

  `uvm_component_utils(t_slow_manager)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = 300; settings.postpone = $urandom_range(7);
  endfunction

  protected virtual function void look(ddr_mc_ports_t p);
    if (p.rst_n && (p.wvalid && p.wready || p.rvalid && p.rready)) beats++;
    super.look(p);
  endfunction

  virtual task body();
    ddr_mc_mirror mirror = new;
    bit           write_first = 1'($urandom_range(1));
    goals.need("a write burst was held back for 10 intervals after a disable"); goals.need("a read burst was held back for 10 intervals after a disable");
    goals.need("the refresh went on: each interval has its REFRESH");
    limits = device_limits(1600); interval = settings.trefi;
    fork watch_cycles(); join_none
    start_dram();
    begin
      ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
      void'(fill.add(1'b1, 2, 32'h2_0000, 256)); void'(fill.add(1'b1, 3, 32'h3_0000, 256));
      run_axi(fill);
      mirror.write_all(fill);
    end
    for (int n = 0; n < 2; n++) held_back(write_first ^ 1'(n), mirror);
    begin
      ddr_mc_list_seq look_ = ddr_mc_list_seq::type_id::create("look_");
      void'(look_.add(1'b0, 2, 32'h2_0000, 256)); void'(look_.add(1'b0, 3, 32'h3_0000, 256));
      run_axi(look_);
      mirror.compare_all(look_);
    end
  endtask

  protected task held_back(bit write, ddr_mc_mirror mirror);
    ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
    bit             refused, b, a;
    bit [31:0]      value;
    int             at_end, from;
    disable_block();
    expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");
    resume_block();
    expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");
    void'(one.add(write, 5, write ? 32'h2_0000 : 32'h3_0000, 256));
    beats = 0;
    if (!write) cfg.axi.r_stall = 100;
    fork run_axi(one); join_none
    if (write) begin
      @(posedge cfg.axi.vif.wvalid) cfg.axi.w_stall = 100;                       // the first beat is on the bus, and no other one follows
      while (beats == 0) clk_rst.wait_cycles(1);
    end else begin
      while (cfg.axi.vif.rvalid !== 1'b1) clk_rst.wait_cycles(1);
    end
    clk_rst.wait_cycles($urandom_range(30));
    raw_access(1'b1, R_CTRL, 32'h0, 4'hf, refused, value, 0);
    from = cycle;
    while (cycle < from + 10 * interval + 20) begin
      raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, $urandom_range(12));
      if (!value[0]) `uvm_error("HELD_BUSY", "STATUS.BUSY is 0 while a burst is outstanding")
    end
    at_end = beats;
    clk_rst.wait_cycles(1);
    `uvm_info("HELD", $sformatf("%0s with POSTPONE %0d: %0d REFRESH commands in the %0d cycles since the enable, a debt of %0d, %0d beats", write ? "write" : "read", settings.postpone,
      refreshed.size(), cycle - enabled_at, value[7:4], at_end), UVM_LOW)
    cfg.axi.w_stall = 0; cfg.axi.r_stall = 0;
    judge_end(write ? "a slow write burst" : "a slow read burst");
    judge_debts(interval, most(answered, column_at), b, a);
    one.items[0].wait_end();
    if (write) mirror.write_all(one); else mirror.compare_all(one);
    goals.hit(write ? "a write burst was held back for 10 intervals after a disable" : "a read burst was held back for 10 intervals after a disable", at_end == int'(write) && beats == 256);
    goals.hit("the refresh went on: each interval has its REFRESH", refreshed.size() >= 10);
    resume_block();
  endtask
endclass

// SW-03 and SW-04: commands of software one after the other, each as soon as STATUS.BUSY is 0, with the values of WAIT at the ends of its bytes
// and of its field. Each value comes twice. In one of the two rounds a write comes too early. The reads of STATUS come in every second
// cycle, and one of the rounds has a read in the last cycle in which BUSY has to be 1. At the end two REFRESH commands come closer than TRFC.
class t_software_wait extends ddr_mc_step_test;
  typedef struct { int written, cycle, wait_; } sent_t;

  protected int    waits[6] = '{0, 1, 2, 255, 256, 4095};
  protected sent_t sent[$];
  protected int    phase_seen[4], commands;            // at the PHY interface
  protected int    status_at[$];
  protected bit    status_busy[$];

  `uvm_component_utils(t_software_wait)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  protected virtual function void look(ddr_mc_ports_t p);
    if (p.phy_cs_n !== 4'hf) for (int phase = 0; phase < 4; phase++) if (p.phy_cs_n[phase] === 1'b0) begin
      commands++; phase_seen[phase]++;
      if (sent.size() > 0 && sent[$].cycle < 0) sent[$].cycle = cycle;
    end
    if (!(p.psel && p.penable && p.pready && !p.pslverr)) return;
    if (p.pwrite && p.paddr == R_SW_CMD) begin sent_t c; c.written = cycle; c.cycle = -1; c.wait_ = int'(p.pwdata[31:20]); sent.push_back(c); end
    if (!p.pwrite && p.paddr == R_STATUS) begin status_at.push_back(cycle); status_busy.push_back(p.prdata[0]); end
  endfunction

  virtual task body();
    int refused_early = 0;
    goals.need("STATUS was read in the last cycle of the wait, for each value of WAIT"); goals.need("a write while a command was under way was refused, for each value of WAIT");
    goals.need("two REFRESH commands came closer than TRFC");
    fork watch_cycles(); join_none
    start_dram();
    disable_block();
    wait_idle();
    clk_rst.wait_cycles(2);
    sent.delete(); status_at.delete(); status_busy.delete(); commands = 0; phase_seen = '{0, 0, 0, 0};
    waits.shuffle();
    foreach (waits[n]) for (int early = 0; early < 2; early++) begin
      bit        refused;
      bit [31:0] value;
      // The long waits are enough for a REFRESH, and the short ones for a PRECHARGE of banks that are closed
      raw_access(1'b1, R_SW_CMD, 32'(waits[n]) << 20 | (waits[n] > 100 ? 32'h2_0000 : 32'h4_0400), 4'hf, refused, value, 0);
      if (refused) `uvm_error("SW_NEXT", $sformatf("a command with WAIT %0d is refused right after STATUS.BUSY was 0", waits[n]))
      if (early) begin
        raw_access(1'b1, R_SW_CMD, 32'h4_0400, 4'hf, refused, value, 0);
        if (!refused) `uvm_error("SW_EARLY", $sformatf("a write to SW_CMD is accepted in the first access after a command with WAIT %0d", waits[n]))
        else refused_early++;
      end
      raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, waits[n] % 2 != early ? 1 : 0);
      while (value[0]) raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, 0);
    end
    clk_rst.wait_cycles(12);
    judge(refused_early);
    too_close();
    resume_block();
  endtask

  protected function void judge(int refused_early);
    bit at_the_end[int];
    int k = 0;
    if (commands != sent.size() || phase_seen[0] != commands) `uvm_error("SW_SENT", $sformatf("%0d commands at the PHY interface, %0d in phase 0, for %0d writes", commands, phase_seen[0], sent.size()))
    foreach (sent[n]) begin
      int last = sent[n].cycle + sent[n].wait_, after = n + 1 < sent.size() ? sent[n+1].written : 1 << 30;
      if (sent[n].cycle <= sent[n].written || sent[n].cycle > sent[n].written + 4) `uvm_error("SW_SENT", $sformatf("the command comes %0d cycles after its write", sent[n].cycle - sent[n].written))
      if (n > 0 && sent[n].cycle - sent[n-1].cycle < sent[n-1].wait_ + 1)
        `uvm_error("SW_DISTANCE", $sformatf("%0d cycles between two commands, and WAIT of the first is %0d", sent[n].cycle - sent[n-1].cycle, sent[n-1].wait_))
      // The command is under way from the cycle after its write to WAIT cycles after its own (5.2#4), and then BUSY falls within 4 cycles (5.1#14)
      for (; k < status_at.size() && status_at[k] < after; k++) begin
        if (status_at[k] <= last && !status_busy[k]) `uvm_error("SW_BUSY", $sformatf("STATUS.BUSY is 0 in cycle %0d after a command with WAIT %0d", status_at[k] - sent[n].cycle, sent[n].wait_))
        if (status_at[k] >= last + 5 && status_busy[k]) `uvm_error("SW_BUSY", $sformatf("STATUS.BUSY is 1 in cycle %0d after a command with WAIT %0d", status_at[k] - sent[n].cycle, sent[n].wait_))
        if (status_at[k] == last) at_the_end[sent[n].wait_] = 1'b1;
      end
    end
    goals.hit("STATUS was read in the last cycle of the wait, for each value of WAIT", at_the_end.num() == 6);
    goals.hit("a write while a command was under way was refused, for each value of WAIT", refused_early == 6);
  endfunction

  // SW-04. Both checkers and ddr_mc_port_rules leave TRFC out for these two commands. The block sends them, since software alone keeps the
  // limits (5.2#5)
  protected task too_close();
    rules_t    saved[2];
    int        before_, distance;
    bit        refused;
    bit [31:0] value;
    clk_rst.wait_cycles(80);
    foreach (saved[at_pins]) begin saved[at_pins] = rules.switches(1'(at_pins)); rules.switch_off(1'(at_pins), rules_t'(1) << TRFC); end
    cfg.probe.close_refreshes = 1'b1;
    before_ = sent.size(); commands = 0;
    for (int n = 0; n < 2; n++) begin
      raw_access(1'b1, R_SW_CMD, 32'h2_0000, 4'hf, refused, value, 0);
      while (refused) raw_access(1'b1, R_SW_CMD, 32'h2_0000, 4'hf, refused, value, 0);
    end
    clk_rst.wait_cycles(12);
    if (sent.size() != before_ + 2 || commands != 2 || sent[$].cycle < 0) `uvm_error("SW_SENT", $sformatf("%0d commands at the PHY interface for two REFRESH with WAIT 0", commands))
    else begin
      distance = sent[$].cycle - sent[$-1].cycle;
      `uvm_info("SW_CLOSE", $sformatf("two REFRESH commands %0d cycles apart", distance), UVM_LOW)
      goals.hit("two REFRESH commands came closer than TRFC", 4 * distance < device_limits(1600).trfc);
    end
    clk_rst.wait_cycles(80);
    cfg.probe.close_refreshes = 1'b0;
    foreach (saved[at_pins]) begin
      rules.set_switches(1'(at_pins), saved[at_pins]);
      if (rules.switches(1'(at_pins)) != saved[at_pins]) `uvm_error("SW_RULES", "the rules were not restored")
    end
  endtask
endclass

// RST-02: a reset of one edge in each of eight states of the work. The cycle that ends with the reset edge shows whether the block was in it. After
// each reset nothing of the time before comes, the DRAM starts again, and 20 bursts bring back what 20 have written.
class t_reset_during extends ddr_mc_step_test;
  typedef enum { OPENING, WRITE_DATA, READ_UNDER_WAY, BEAT_WAITS, RESPONSE_WAITS, IN_TRFC, DEBT_OF_3, COMMAND_UNDER_WAY } state_e;

  protected bit [7:0] hit;                             // the states in the cycle of the last reset edge
  protected bit       after_reset_, was_reset;
  protected int       strays;
  protected int       reads_sent, lines_back, opened, due, paid, debt_seen;
  protected int       software_until;

  `uvm_component_utils(t_reset_during)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = 320; settings.postpone = 7;
  endfunction

  protected virtual function void look(ddr_mc_ports_t p);
    if (after_reset_ && p.rst_n && (p.phy_cs_n !== 4'hf || p.phy_wrdata_en !== 0 || p.phy_rddata_en !== 0 || p.rvalid !== 1'b0 || p.bvalid !== 1'b0 || p.phy_rddata_valid !== 1'b0 || p.irq !== 1'b0)) strays++;
    if (p.phy_cs_n !== 4'hf) for (int phase = 0; phase < 4; phase++) case (command_in(p, phase).kind)
      ddr_pkg::ACTIVATE: opened++;                     // without a READ or WRITE yet
      ddr_pkg::READ:     begin opened = 0; reads_sent++; end
      ddr_pkg::WRITE:    opened = 0;
      ddr_pkg::MRS:      after_reset_ = 1'b0;          // the new start
      default: ;
    endcase
    if (p.phy_rddata_valid) lines_back++;
    if (p.rst_n && p.psel && p.penable && !p.pwrite && p.paddr == R_STATUS) debt_seen = int'(p.prdata[7:4]);
    if (!p.rst_n && !was_reset) begin
      hit[OPENING] = opened > 0; hit[WRITE_DATA] = p.phy_wrdata_en != 0; hit[READ_UNDER_WAY] = reads_sent > lines_back; hit[BEAT_WAITS] = p.rvalid && !p.rready;
      hit[RESPONSE_WAITS] = p.bvalid && !p.bready; hit[IN_TRFC] = refreshed.size() > 0 && 4 * (cycle - refreshed[$]) < 280 - 4;
      hit[DEBT_OF_3] = (cycle - enabled_at - 1) / settings.trefi - refreshed.size() == 3 && debt_seen == 3;
      hit[COMMAND_UNDER_WAY] = commanded > 0 && cycle > commanded && cycle < software_until;
      opened = 0; reads_sent = 0; lines_back = 0; strays = 0; after_reset_ = 1'b1;
    end
    was_reset = !p.rst_n;
  endfunction

  virtual task body();
    state_e   order[8];
    bit [7:0] seen;
    state_e   s;
    goals.need("a reset came in each of the eight states"); goals.need("20 bursts were read back after each reset");
    foreach (order[n]) order[n] = state_e'(n);
    order.shuffle();
    fork watch_cycles(); join_none
    foreach (order[n]) begin
      ddr_mc_mirror   mirror = new;
      ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes"), reads = ddr_mc_list_seq::type_id::create("reads");
      s = order[n];
      start_dram();
      software_until = 0;
      reach(s);
      reset_block(1);
      cfg.axi.r_stall = 0; cfg.axi.b_stall = 0;
      clk_rst.wait_cycles(1);
      if (!hit[s]) `uvm_error("TEST", $sformatf("the reset did not come in the state %0s, but in %b", s.name(), hit)) else seen[s] = 1'b1;
      expect_reset_values({"after a reset in the state ", s.name()});
      clk_rst.wait_cycles(80);                         // longer than TRFC and any latency
      if (strays != 0) `uvm_error("AFTER_RESET", $sformatf("%0d cycles with a command, a beat or a response after a reset in the state %0s", strays, s.name()))
      start_dram();
      for (int k = 0; k < 20; k++) begin
        addr_t at = addr_t'(32'h40_0000) + addr_t'(32'h1040 * k);
        void'(writes.add(1'b1, k % 16, at, 1 + k % 8)); void'(reads.add(1'b0, k % 16, at, 1 + k % 8));
      end
      run_axi(writes); mirror.write_all(writes);
      run_axi(reads); mirror.compare_all(reads);
      goals.hit("20 bursts were read back after each reset", n == 7 && mirror.wrong == 0);
      wait_served();
      reset_block(2);
    end
    start_dram();
    goals.hit("a reset came in each of the eight states", seen == '1);
  endtask

  // Returns right after an edge, so that the reset edge is the next one
  protected task reach(state_e s);
    ddr_mc_list_seq    list = ddr_mc_list_seq::type_id::create("list");
    ddr_mc_traffic_seq stream = ddr_mc_traffic_seq::type_id::create("stream");
    bit                refused;
    bit [31:0]         value;
    case (s)
      OPENING, READ_UNDER_WAY, BEAT_WAITS: begin
        void'(list.add(1'b1, 1, 32'h8000, 16));
        run_axi(list);
        wait_served();
        list = ddr_mc_list_seq::type_id::create("list");
        void'(list.add(1'b0, 2, s == OPENING ? 32'h4_8000 : 32'h8000, s == BEAT_WAITS ? 16 : 2));      // another row, which has to be opened
        if (s == BEAT_WAITS) cfg.axi.r_stall = 100;
        opened = 0;
        fork run_axi(list); join_none
        case (s)
          OPENING:        until_seen(ddr_pkg::ACTIVATE);
          READ_UNDER_WAY: until_seen(ddr_pkg::READ);
          default:        do @(cfg.probe.cb); while (!cfg.probe.cb.now.rvalid);
        endcase
      end
      WRITE_DATA: begin
        // Two beats make a line, so the data of a long burst comes in every second cycle. After three of them the next cycle has data again
        bit [5:0] data = '0;
        void'(list.add(1'b1, 1, 32'h8000, 128));
        fork run_axi(list); join_none
        while (!(data[1] && data[3] && data[5])) begin @(cfg.probe.cb); data = {data[4:0], cfg.probe.cb.now.phy_wrdata_en != 0}; end
      end
      RESPONSE_WAITS: begin
        cfg.axi.b_stall = 100;
        void'(list.add(1'b1, 1, 32'h8000, 4));
        fork run_axi(list); join_none
        do @(cfg.probe.cb); while (!cfg.probe.cb.now.bvalid);
      end
      IN_TRFC: begin
        until_seen(ddr_pkg::REFRESH);
        repeat ($urandom_range(60)) @(cfg.probe.cb);
      end
      DEBT_OF_3: begin
        for (int row = 0; row < 4; row++) stream.patches.push_back(32'h40_0000 + 32'h4000 * row);
        stream.count = 1_000_000; stream.longest = 2; stream.longs = 0; stream.late_address = 0; stream.late_data = 0; stream.unaligned = 0; stream.patch_bytes = 16;
        fork run_axi(stream); join_none
        repeat (longest_wait) begin
          raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, 0);
          if (value[7:4] == 3) break;
        end
        stream.stop_here();
      end
      COMMAND_UNDER_WAY: begin
        disable_block();
        clk_rst.wait_cycles(2);
        raw_access(1'b1, R_SW_CMD, 32'd200 << 20 | 32'h2_0000, 4'hf, refused, value, 0);
        repeat ($urandom_range(150)) @(cfg.probe.cb);
        software_until = commanded + 200;
      end
    endcase
  endtask

  protected task until_seen(ddr_pkg::command_e kind);
    bit found = 1'b0;
    while (!found) begin
      @(cfg.probe.cb);
      for (int phase = 0; phase < 4; phase++) if (command_in(cfg.probe.cb.now, phase).kind == kind) found = 1'b1;
    end
  endtask
endclass

// STAT-03: the bench sets the five counters to FFFF_FFFE, because no test can wait for so many commands. Five commands of each kind and five
// cycles with STATUS.BUSY at 1 take each counter over the end. The scoreboard gets the same number and counts on from there.
class t_count_wrap extends ddr_mc_step_test;
  localparam bit [31:0] FROM = 32'hffff_fffe;
  protected bit [4:0]    last, wrapped;                // by counter: FFFF_FFFF was read, and 0 or more after it
  protected ddr_mc_inner inner;

  `uvm_component_utils(t_count_wrap)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = 5000;                             // no refresh of the block between the bursts
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(ddr_mc_inner)::get(this, "", "inner", inner)) `uvm_fatal("TEST", "the top gives no way to the counters")
  endfunction

  virtual task body();
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    bit             refused;
    bit [31:0]      value;
    goals.need("each of the five counters went from FFFF_FFFF to 0");
    fork watch_cycles(); join_none
    start_dram();
    for (int n = 0; n < 5; n++) void'(fill.add(1'b1, n, 32'h4_0000 * n, 2));
    run_axi(fill);
    // Five bursts of one line, each in another row of the bank: five ACTIVATE and five READ, then five WRITE
    jump();
    for (int write = 0; write < 2; write++) for (int n = 0; n < 5; n++) begin
      ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
      void'(one.add(1'(write), n, 32'h4_0000 * n, 2));
      run_axi(one);
      wait_served();
      clk_rst.wait_cycles(5);
      if (!write) begin compare(0, n + 1); compare(2, n + 1); end else compare(1, n + 1);
    end
    // STAT_REF and STAT_CYCLES. A PRECHARGE with WAIT 3 takes five cycles, from the one after its write to the third after its own
    disable_block();
    jump();
    for (int n = 0; n < 5; n++) begin
      raw_access(1'b1, R_SW_CMD, 32'd75 << 20 | 32'h2_0000, 4'hf, refused, value);
      wait_idle();
      clk_rst.wait_cycles(5);
      compare(3, n + 1);
    end
    for (int n = 1; n <= 5; n++) begin
      int busy;
      jump();
      raw_access(1'b1, R_SW_CMD, 32'd3 << 20 | 32'h4_0400, 4'hf, refused, value);
      raw_access(1'b0, R_STAT_CYCLES, 0, 4'hf, refused, value, n - 1);
      clk_rst.wait_cycles(1);
      busy = accessed - commanded - 1;                 // STATUS.BUSY was 1 in the cycles before that of the read
      if (busy > command_at[ddr_pkg::PRECHARGE_ALL] - commanded + 3) busy = -1;
      if (busy >= 0 && value != FROM + 32'(busy)) `uvm_error("COUNT_WRAP", $sformatf("STAT_CYCLES is %h after %0d cycles with STATUS.BUSY at 1", value, busy))
      if (value == '1) last[4] = 1'b1;
      if (value < 32'd10) wrapped[4] = 1'b1;
      wait_idle();
      clk_rst.wait_cycles(5);
      raw_access(1'b0, R_STAT_CYCLES, 0, 4'hf, refused, value);
      if (value - FROM < 5 || value - FROM > 8) `uvm_error("COUNT_WRAP", $sformatf("STAT_CYCLES is %h after a command that takes 5 cycles", value))
    end
    goals.hit("each of the five counters went from FFFF_FFFF to 0", last == '1 && wrapped == '1);
    resume_block();
  endtask

  // The block has nothing to do, so no counter moves while the bench sets them
  protected task jump();
    wait_idle();
    clk_rst.wait_cycles(ddr_mc_scoreboard::AHEAD + 4);
    inner.set_counters(FROM);
    env.scoreboard.counters_set(FROM);
    for (int k = 0; k < 5; k++) compare(k, 0);
  endtask

  protected task compare(int k, int added);
    bit        refused;
    bit [31:0] value;
    raw_access(1'b0, R_STAT_RD + 12'(4 * k), 0, 4'hf, refused, value);
    if (value !== FROM + 32'(added)) `uvm_error("COUNT_WRAP", $sformatf("the counter at %h is %h, %0d after it was %h", R_STAT_RD + 12'(4 * k), value, added, FROM))
    if (value == '1) last[k] = 1'b1;
    if (last[k] && value == 0) wrapped[k] = 1'b1;
  endtask
endclass
