// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Directed tests for the bins and covers that the other tests leave open. Each works until its goals are met, and takes its goals from the
// counts of ddr_mc_coverage. The scoreboard, ddr_rules and ddr_mc_port_rules judge what the block does.

// Traffic with many short bursts to a few rows, and limits that change between them
virtual class ddr_mc_row_traffic_test extends ddr_mc_base_test;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
    settings.postpone = 0;                             // a REFRESH comes early after each interval, whatever waits
    settings.trefi = settings.speed == DDR4_2400 ? 160 : 125;                // more than TRFC / 4 + 40
    cfg.apb.err_mode = APB_ERR_TO_SEQ;
  endfunction

  protected task run_traffic(int unsigned rows, int unsigned banks, int unsigned bursts, int unsigned longest, int unsigned reads);
    ddr_mc_traffic_seq traffic = ddr_mc_traffic_seq::type_id::create("traffic");
    traffic.patch_bytes = 64;
    traffic.spread(settings.map_rows < 0 ? 2 : settings.map_rows, rows, banks);
    traffic.count = bursts; traffic.longest = longest; traffic.singles = 60; traffic.longs = 0; traffic.reads = reads; traffic.with_holes = 0;
    traffic.late_address = 0; traffic.late_data = 0;
    run_axi(traffic);
    wait_served();
  endtask

  protected task use_limits(limits_t l);
    disable_block();
    write_limits(l);
    rules.set_limits(l);
    resume_block();
  endtask

endclass

// LIM-04: with the limits of the device, each limit is met exactly at the pins
class t_pin_limits extends ddr_mc_row_traffic_test;
  `uvm_component_utils(t_pin_limits)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // A PRECHARGE of software and a ZQCL stand in phase 0, and no TRP of the device is a multiple of 4, so this row cannot be exact there
  virtual task body();
    rules_t wanted = limit_rules() & ~(rules_t'(1) << TRP_MRS);
    int     sets = 0;
    goals.need("each limit of the device was met exactly at the pins");
    start_dram();
    while (sets < 12 && (rules.log(1'b1).never_exact(wanted)) != "") begin
      case (sets % 3)
        0: run_traffic(2, 4, 120, 2, 50);
        1: run_traffic(8, 4, 100, 1, 80);
        default: run_traffic(4, 2, 100, 4, 30);
      endcase
      sets++;
    end
    `uvm_info("AT_PINS", $sformatf("%s: %0d sets of bursts, not met exactly:%s", settings.speed.name(), sets, rules.log(1'b1).never_exact(wanted)), UVM_LOW)
    goals.hit("each limit of the device was met exactly at the pins", rules.log(1'b1).never_exact(wanted) == "");
  endtask
endclass

// ... and at the other speed
class t_pin_limits_2400 extends t_pin_limits;
  `uvm_component_utils(t_pin_limits_2400)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.speed = DDR4_2400;
    super.choose();
  endfunction
endclass

// LIM-09 at DDR4-1600 and, as the class below, LIM-08 at DDR4-2400. Both do the same at their speed.
//   1. With limits of its own, each row of section 5.7 is met exactly by a command that no other row holds back, with each remainder of
//      the limit by 4 and from each phase. The test changes the remainders for the bins that are still open.
//   2. TRC goes from below TRAS + TRP to above it, one clock at a time, so that either way to a REFRESH decides and the other one is
//      just over. The rows that need software come at the end.
// Then each row has been met at the limit, one above, two or three above, and further away.
class t_limit_phases extends ddr_mc_row_traffic_test;
  localparam int PATHS = ddr_mc_distances::PATHS;

  protected ddr_mc_distances seen;

  `uvm_component_utils(t_limit_phases)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    goals.need("each limit was met exactly with each remainder and from each phase");
    goals.need("each row was met at four distances");
    seen = env.coverage.distances;
    start_dram();
    all_phases();
    around_refresh();
    by_software();
    what_is_left();
    `uvm_info("DISTANCES", $sformatf("open distances:%s", distance_names()), UVM_LOW)
    goals.hit("each row was met at four distances", open_distances() == 0);
  endtask

  // 1 ---------------------------------------------------------------------------------------------------------------------------

  protected static function bit has_register(int path);
    return !(path inside {ddr_mc_distances::RD_RD_S, ddr_mc_distances::WR_WR_S, ddr_mc_distances::PRE_MRS});
  endfunction

  protected function int open_phases();
    open_phases = 0;
    for (int p = 0; p < PATHS; p++) if (has_register(p)) open_phases += open_of(p, 0) + open_of(p, 1) + open_of(p, 2) + open_of(p, 3);
  endfunction

  protected function int open_of(int path, int rest);
    open_of = 0;
    for (int phase = 0; phase < 4; phase++) if (seen.alone[path][rest][phase] == 0) open_of++;
  endfunction

  // The value of least to most that is next to `value` and brings the limits of these rows to a remainder with the most open bins. `more`
  // is what the limit has beside the field
  protected function int choose_rest(int value, int least, int most, int path, int other = -1, int more = 0);
    int first = $urandom_range(3), best = -1, best_open = -1;
    if (value > most - 3) value = most - 3;
    if (value < least) value = least;
    for (int k = 0; k < 4; k++) begin
      int v = value + (first + k) % 4;
      int still = open_of(path, (v + more) % 4) + (other >= 0 ? open_of(other, (v + more) % 4) : 0);
      if (still > best_open) begin best = v; best_open = still; end
    end
    return best;
  endfunction

  // Each kind of settings lets other rows decide. The rows of one kind have limits far enough from each other
  protected function limits_t next_limits(int kind);
    limits_t l = device_limits(settings.speed == DDR4_2400 ? 2400 : 1600);
    int      trcd = 5, tras = 16, trp = 6, trc = 20, trtp = 4, twr = 8, tfaw = 16, trfc = 80;
    case (kind)
      0: begin trc = $urandom_range(90, 60); trp = 5; end                                         // TRC, to the same bank and to REFRESH
      1: begin tras = $urandom_range(55, 45); trp = 8; end                                        // TRAS, and TRP after it
      2: begin trtp = 9; twr = 14; trp = 14; trcd = 12; end                                       // the end of a row, and the begin of the next one
      default: begin tfaw = $urandom_range(55, 40); trcd = 9; end                                 // four ACTIVATEs
    endcase
    l.trcd = choose_rest(trcd, 4, 31, ddr_mc_distances::ACT_COL);
    l.tras = choose_rest(tras, 16, 63, ddr_mc_distances::ACT_PRE);
    l.trc = choose_rest(trc, 20, 127, ddr_mc_distances::ACT_ACT, ddr_mc_distances::ACT_REF);
    l.trp = choose_rest(trp, 4, 31, ddr_mc_distances::PRE_ACT, ddr_mc_distances::PRE_REF);
    l.trtp = choose_rest(trtp, 4, 15, ddr_mc_distances::RD_PRE);
    l.twr = choose_rest(twr, 8, 31, ddr_mc_distances::WR_PRE, -1, l.cwl + 4);
    l.trrd_s = choose_rest(4, 4, 15, ddr_mc_distances::ACT_ACT_S);
    l.trrd_l = choose_rest(5, 4, 15, ddr_mc_distances::ACT_ACT_L);
    l.tfaw = choose_rest(tfaw, 16, 63, ddr_mc_distances::FOUR_ACTS);
    l.tccd_l = choose_rest(5, 4, 15, ddr_mc_distances::RD_RD_L, ddr_mc_distances::WR_WR_L);
    l.trtw = choose_rest(l.cl - l.cwl + 6, l.cl - l.cwl + 6, 31, ddr_mc_distances::RD_WR);
    l.twtr_s = choose_rest(1, 1, 15, ddr_mc_distances::WR_RD_S, -1, l.cwl + 4);
    l.twtr_l = choose_rest(6, 1, 15, ddr_mc_distances::WR_RD_L, -1, l.cwl + 4);
    l.trfc = choose_rest(trfc, 64, 1023, ddr_mc_distances::REF_ANY);
    return l;
  endfunction

  protected task all_phases();
    int sets = 0;
    settings_short_interval();
    while (sets < 60 && open_phases() > 0) begin
      limits_t l = next_limits(sets % 4);
      use_limits(l);
      case (sets % 4)
        0, 1:    run_traffic(8, 4, 60, 1, 50);
        2:       run_traffic(4, 4, 60, 2, $urandom_range(1) ? 50 : 80);
        default: run_traffic(12, 4, 60, 1, 50);
      endcase
      sets++;
    end
    `uvm_info("PHASES", $sformatf("%s: %0d settings, open bins %0d%s", settings.speed.name(), sets, open_phases(), open_names()), UVM_LOW)
    goals.hit("each limit was met exactly with each remainder and from each phase", open_phases() == 0);
  endtask

  protected function string open_names();
    for (int p = 0; p < PATHS; p++)
      if (has_register(p))
        for (int rest = 0; rest < 4; rest++)
          for (int phase = 0; phase < 4; phase++)
            if (seen.alone[p][rest][phase] == 0) begin
              ddr_mc_distances::path_e path = ddr_mc_distances::path_e'(p);
              open_names = {open_names, $sformatf(" %s/%0d/%0d", path.name(), rest, phase)};
            end
  endfunction

  // With so short a TRFC the interval can be short too, and each interval has a REFRESH
  protected task settings_short_interval();
    bit        refused;
    bit [31:0] value;
    disable_block();
    raw_access(1'b1, R_REFRESH, 32'd70, 4'hf, refused, value);
    if (refused) `uvm_error("REFRESH_REFUSED", "the block refused REFRESH while it is disabled")
    resume_block();
  endtask

  // 2 ---------------------------------------------------------------------------------------------------------------------------

  protected function int open_distances();
    open_distances = 0;
    foreach (seen.near[p]) for (int d = 0; d < 4; d++) if (seen.near[p][d] == 0) open_distances++;
  endfunction

  protected function string distance_names();
    static string at[4] = '{"at the limit", "one above", "two or three above", "further"};
    foreach (seen.near[p])
      for (int d = 0; d < 4; d++) begin
        ddr_mc_distances::path_e path = ddr_mc_distances::path_e'(p);
        if (seen.near[p][d] == 0) distance_names = {distance_names, " ", path.name(), " ", at[d]};
      end
  endfunction

  protected function bit all_near(int path);
    return seen.near[path][0] > 0 && seen.near[path][1] > 0 && seen.near[path][2] > 0 && seen.near[path][3] > 0;
  endfunction

  protected task around_refresh();
    int over[6] = '{-1, 1, 2, -2, 0, 9}, sets = 0;
    while (sets < 24 && !(all_near(ddr_mc_distances::ACT_REF) && all_near(ddr_mc_distances::PRE_REF))) begin
      limits_t l = device_limits(settings.speed == DDR4_2400 ? 2400 : 1600);
      l.trcd = 4; l.trtp = 4; l.twr = 8; l.tras = 30; l.trp = 8 + sets / 6; l.trc = l.tras + l.trp + over[sets % 6]; l.trfc = 80;
      use_limits(l);
      run_traffic(8, 4, 60, 1, 100);
      sets++;
    end
    `uvm_info("AROUND", $sformatf("%0d settings around a REFRESH, open distances %0d", sets, open_distances()), UVM_LOW)
  endtask

  // PRECHARGE to ZQCL, and REFRESH to REFRESH. A pair of commands shows how many slots the software leaves between them, and then the limit
  // in the register goes to this number and to 1, 2 and 7 below it. The row holds for MRS too, but no mode register changes after step 6 of
  // the start (Q-23). The PRECHARGE names one bank, because one of all banks counts only for open ones. ZQCL keeps the DRAM busy for TZQINIT, and each round has two REFRESH commands, as many as the DRAM needs
  protected task by_software();
    int      over[4] = '{0, 1, 2, 7}, pre_apart, ref_apart, rounds = 0;
    limits_t l = device_limits(settings.speed == DDR4_2400 ? 2400 : 1600);
    disable_block();
    l.trp = 11; l.trfc = 80;
    while (rounds < 12 && !(all_near(ddr_mc_distances::PRE_MRS) && all_near(ddr_mc_distances::REF_ANY))) begin
      wait_idle();
      write_limits(l); rules.set_limits(l);
      command_pair(32'h4_0000, 32'h6_0400, 3, 260, pre_apart);
      command_pair(32'h2_0000, 32'h2_0000, 20, 25, ref_apart);
      l.trp = pre_apart - over[rounds % 4]; l.trfc = ref_apart - over[rounds % 4];
      rounds++;
    end
    `uvm_info("SOFTWARE", $sformatf("%0d rounds, PRECHARGE to ZQCL %0d slots, REFRESH to REFRESH %0d slots, open distances %0d", rounds, pre_apart, ref_apart, open_distances()), UVM_LOW)
    wait_idle();
    resume_block();
  endtask

  // Two commands of software, each with its WAIT. The second goes out as soon as the block takes it. `apart` is their distance in slots
  protected task command_pair(bit [31:0] first, bit [31:0] second, int first_wait, int second_wait, output int apart);
    int at[2], n = 0;
    fork
      begin
        software_command(first | 32'(first_wait) << 20);
        software_command(second | 32'(second_wait) << 20);
      end
      while (n < 2) begin
        @(cfg.probe.cb);
        if (!cfg.probe.cb.now.phy_cs_n[0]) begin at[n] = clk_rst.cycle; n++; end
      end
    join
    apart = 4 * (at[1] - at[0]);
  endtask

  // A distance that the settings before have left out by chance
  protected task what_is_left();
    int sets = 0;
    while (sets < 20 && open_distances() > 0) begin
      use_limits(next_limits($urandom_range(3)));
      run_traffic(4, 4, 80, 1, 50);
      sets++;
    end
  endtask

  // Until the last command of software has ended
  protected task wait_idle();
    bit        refused;
    bit [31:0] status = 1;
    repeat (longest_wait) if (status[0]) raw_access(1'b0, R_STATUS, 0, 4'hf, refused, status);
  endtask

  // The block refuses the write while the command before it is under way
  protected task software_command(bit [31:0] value);
    bit        refused = 1'b1;
    bit [31:0] nothing;
    repeat (longest_wait) if (refused) raw_access(1'b1, R_SW_CMD, value, 4'hf, refused, nothing, 0);
    if (refused) `uvm_error("HANG", "the block takes no command of software")
  endtask
endclass

// ... and at the other speed
class t_limit_phases_2400 extends t_limit_phases;
  `uvm_component_utils(t_limit_phases_2400)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.speed = DDR4_2400;
    super.choose();
  endfunction
endclass

// PHY-06: CL and CWL with each remainder by 4, and two starts with high values (4.3 has CL up to 24 and CWL up to 20). The DRAM starts again for
// each of them, because no mode register changes after step 6 of the start (Q-23).
class t_latencies extends ddr_mc_base_test;
  protected ddr_mc_mode_sw platform;
  protected bit [3:0]      reads, writes;              // the phases in which a READ and a WRITE stood since the last start

  `uvm_component_utils(t_latencies)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
    ddr_mc_sw::type_id::set_type_override(ddr_mc_mode_sw::get_type());
  endfunction

  virtual task body();
    int first = $urandom_range(3);
    goals.need("a READ and a WRITE stood in each phase with each remainder of CL and of CWL");
    goals.need("a READ stood in each phase with CL 24, and a WRITE with CWL 16");
    goals.need("a READ stood in each phase with CL 22, and a WRITE with CWL 18");
    if (!$cast(platform, env.sw)) `uvm_fatal("CFG", "the C driver has not the platform of this test")
    fork watch_phases(); join_none
    for (int k = 0; k < 4; k++) start_and_run(9 + (first + k) % 4, 9 + (first + k) % 4, k > 0);
    goals.hit("a READ and a WRITE stood in each phase with each remainder of CL and of CWL", env.coverage.cg_phy_06.x_phase.get_inst_coverage() == 100.0);
    // Now the data of a READ begins up to 6 cycles after the cycle of the command, and that of a WRITE 4 or 5 cycles after it
    start_and_run(24, 16, 1'b1);
    goals.hit("a READ stood in each phase with CL 24, and a WRITE with CWL 16", reads == '1 && writes == '1);
    start_and_run(22, 18, 1'b1);
    goals.hit("a READ stood in each phase with CL 22, and a WRITE with CWL 18", reads == '1 && writes == '1);
  endtask

  protected task start_and_run(int cl, int cwl, bit again);
    if (again) disable_block();
    set_latency(cl, cwl);
    start_dram();
    reads = '0; writes = '0;
    for (int round = 0; round < 8 && (round == 0 || reads != '1 || writes != '1); round++) begin
      ddr_mc_traffic_seq traffic = ddr_mc_traffic_seq::type_id::create("traffic");
      traffic.spread(2, 4, 4);
      traffic.patch_bytes = 64; traffic.count = 120; traffic.longest = 4; traffic.singles = 50; traffic.longs = 0; traffic.late_address = 0; traffic.late_data = 0;
      run_axi(traffic);
      wait_served();
    end
  endtask

  protected task watch_phases();
    forever begin
      @(cfg.probe.cb);
      if (cfg.probe.cb.now.phy_cs_n !== 4'hf)
        for (int phase = 0; phase < 4; phase++) begin
          command_t c = command_in(cfg.probe.cb.now, phase);
          if (c.kind == ddr_pkg::READ) reads[phase] = 1'b1;
          if (c.kind == ddr_pkg::WRITE) writes[phase] = 1'b1;
        end
    end
  endtask

  // The codes of [2], in the bits 12, 6 to 4 and 2 of MR0 and in the bits 5 to 3 of MR2. The DRAM model has them too, and a wrong one here gives wrong
  // data. Odd distances move the commands through all phases
  protected function void set_latency(int cl, int cwl);
    settings_t of_device = phy_settings(1600);
    limits_t   l = device_limits(1600);
    bit [4:0]  read_code = cl <= 16 ? 5'(cl - 9) : cl == 22 ? 5'd10 : 5'd11;
    bit [2:0]  write_code = cwl <= 12 ? 3'(cwl - 9) : 3'(cwl / 2 - 3);
    if (!(cl inside {[9:16], 22, 24}) || !(cwl inside {[9:12], 14, 16, 18, 20})) `uvm_fatal("LATENCY", "the test has no code for this latency")
    l.cl = cl; l.cwl = cwl; l.trtw = cl - cwl + 7; l.tccd_l = 5; l.trrd_s = 5; l.trrd_l = 7; l.trp = 13; l.twtr_s = 3; l.twtr_l = 7;
    platform.set_start(l, of_device.mode[0] & ~14'h1074 | 14'(read_code[4]) << 12 | 14'(read_code[3:1]) << 4 | 14'(read_code[0]) << 2,
      of_device.mode[2] & ~14'h0038 | 14'(write_code) << 3, rules);
  endfunction
endclass

// REF-09: the debts of 7 and 8 before a refresh, with reads, writes and both waiting, and a debt of 8 with nothing that waits.
class t_refresh_states extends ddr_mc_stream_test;
  localparam int DEVICE = 160, SHORT = 70;             // cycles: the interval of the DRAM, and a shorter one of the block

  `uvm_component_utils(t_refresh_states)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
    settings.trefi = DEVICE;
    settings.postpone = 7;
    cfg.apb.err_mode = APB_ERR_TO_SEQ;
  endfunction

  virtual task body();
    int unsigned shares[3] = '{100, 0, 50};
    limits_t     l = device_limits(1600);
    int          earlier;
    goals.need("a debt of 7 and one of 8 fell with reads, with writes and with both waiting"); goals.need("a debt of 8 fell with nothing that waits");
    start_dram();
    l.trfc = 64;                                       // 16 cycles, and with the 40 of section 5.8 less than TREFI
    shares.shuffle();
    foreach (shares[n])
      for (int postpone = 6; postpone <= 7; postpone++) begin
        disable_block();
        write_limits(l); rules.set_limits(l);
        write_refresh(postpone, DEVICE);
        resume_block();
        one_kind_of_traffic(shares[n], postpone + 1);
      end
    goals.hit("a debt of 7 and one of 8 fell with reads, with writes and with both waiting", falls(ddr_mc_coverage::READS) && falls(ddr_mc_coverage::WRITES) && falls(ddr_mc_coverage::BOTH));
    // Two intervals of the block end within each TRFC, so the debt grows by 1 with each REFRESH, up to 9. There is no traffic, so nothing waits
    // for it. The DRAM gets a REFRESH every 142 cycles, more than it needs
    disable_block();
    l.trfc = 4 * 2 * SHORT + 8;
    write_limits(l); rules.set_limits(l);
    write_refresh(7, SHORT);
    earlier = env.coverage.retired[8][ddr_mc_coverage::NO_TRAFFIC];   // at the end of the traffic it may have come already
    resume_block();
    repeat (longest_wait) begin
      if (env.coverage.retired[8][ddr_mc_coverage::NO_TRAFFIC] > earlier) break;
      clk_rst.wait_cycles(1);
    end
    `uvm_info("NO_TRAFFIC", $sformatf("a debt of 8 without traffic fell %0d times before the last part", earlier), UVM_LOW)
    goals.hit("a debt of 8 fell with nothing that waits", env.coverage.retired[8][ddr_mc_coverage::NO_TRAFFIC] > earlier);
    // The rest of the debt goes in one row, because it grows no more
    disable_block();
    l.trfc = 64;
    write_limits(l); rules.set_limits(l);
    resume_block();
  endtask

  protected function bit falls(ddr_mc_coverage::traffic_e traffic);
    return env.coverage.retired[7][traffic] > 0 && env.coverage.retired[8][traffic] > 0;
  endfunction

  protected task write_refresh(int postpone, int interval);
    bit        refused;
    bit [31:0] value;
    raw_access(1'b1, R_REFRESH, 32'(postpone) << 16 | 32'(interval), 4'hf, refused, value);
    if (refused) `uvm_error("REFRESH_REFUSED", "the block refused REFRESH while it is disabled")
  endtask

  // Each request needs another row of one bank, so some of them always wait. Reads to open rows come so fast that the block has none left for
  // some cycles, and then it pays its debt
  protected task one_bank_stream();
    stream = ddr_mc_traffic_seq::type_id::create("stream");
    stream.count = 1_000_000; stream.longest = 2; stream.longs = 0; stream.late_address = 0; stream.late_data = 0; stream.patch_bytes = 64;
    stream.spread(2, 8, 1);
    fork
      run_axi(stream);
    join_none
  endtask

  // Until a refresh has gone at this debt. The stream writes its lines first, and after that only the share of reads counts
  protected task one_kind_of_traffic(int unsigned reads, int debt);
    ddr_mc_coverage::traffic_e traffic = reads == 100 ? ddr_mc_coverage::READS : reads == 0 ? ddr_mc_coverage::WRITES : ddr_mc_coverage::BOTH;
    int                        earlier = env.coverage.retired[debt][traffic];
    one_bank_stream();
    stream.reads = reads;
    repeat (longest_wait) begin
      if (env.coverage.retired[debt][traffic] > earlier) break;
      clk_rst.wait_cycles(1);
    end
    end_stream();
  endtask
endclass

// RST-03: a reset comes while each output has another value than after it
class t_reset_outputs extends ddr_mc_directed_test;
  localparam int OUTPUTS = 13;

  protected bit [OUTPUTS-1:0] covered;
  protected bit               accesses_on;

  `uvm_component_utils(t_reset_outputs)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.map_mode = $urandom_range(2);
    settings.trefi = 125;                              // more than TRFC / 4 + 40
  endfunction

  virtual task body();
    int resets = 0;
    goals.need("a reset came while each output but PREADY had another value");
    while (resets < 12 && covered != '1) begin
      start_dram();
      reset_with_most();
      resets++;
    end
    `uvm_info("RESETS", $sformatf("%0d resets, outputs %b", resets, covered), UVM_LOW)
    goals.hit("a reset came while each output but PREADY had another value", covered == '1);
    start_dram();
  endtask

  // The outputs that have another value than after a reset, in the middle of a cycle
  protected function bit [OUTPUTS-1:0] away();
    ddr_mc_ports_t s = cfg.probe.now;
    return {s.phy_rddata_en != 0, s.phy_wrdata_en != 0, s.phy_cs_n != 4'hf, s.phy_cke, s.phy_reset_n, s.bvalid, s.rvalid, s.wready, s.awready, s.arready,
            s.prdata != 0, s.pslverr, s.irq};
  endfunction

  // Traffic, a refused burst with its interrupt, and accesses to the registers without a pause. The reset waits for one of the outputs that are left,
  // and takes the others with it that are away from their values too
  protected task reset_with_most();
    ddr_mc_traffic_seq traffic = ddr_mc_traffic_seq::type_id::create("traffic");
    ddr_mc_list_seq    bad = ddr_mc_list_seq::type_id::create("bad");
    int                target = 0;
    expect_write(R_INT_ENABLE, 32'h7, 1'b0, "before the traffic");
    void'(bad.add(1'b1, 3, 32'h100, 1, 2));
    run_axi(bad);
    while (covered[target]) target++;
    traffic.count = 1_000_000; traffic.spread(2, 2, 2); traffic.late_address = 0; traffic.late_data = 0; traffic.longest = 8; traffic.longs = 0;
    accesses_on = 1'b1;
    fork
      run_axi(traffic);
      while (accesses_on) begin
        bit        refused;
        bit [31:0] value;
        if ($urandom_range(1)) raw_access(1'b0, R_ID, 0, 4'hf, refused, value, 0); else raw_access(1'b0, 12'h034, 0, 4'hf, refused, value, 0);
      end
    join_none
    clk_rst.wait_cycles($urandom_range(300, 150));
    repeat (longest_wait) begin
      @(negedge clk_rst.clk);
      if (away()[target]) break;
    end
    covered |= away();
    accesses_on = 1'b0;
    traffic.stop_here();
    reset_block(1);
    wait fork;
  endtask
endclass

// RST-04: a read of a line that nobody has written brings X on RDATA. axi4_if and the monitor of the agent take each X there for an error, so in the
// cycles of these beats alone the assertions of axi4_if are off, and the monitor counts its message AXI4_UNKNOWN as information. In these
// cycles ap_controls_known still looks at the outputs that the item names, and the scoreboard at RID, RRESP and RLAST of each beat.
class t_unwritten_line extends ddr_mc_directed_test;
  `uvm_component_utils(t_unwritten_line)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    ddr_mc_list_seq few = ddr_mc_list_seq::type_id::create("few");
    int             unknown = 0;
    goals.need("X stood on the data of a line that nobody has written");
    start_dram();
    // Reads of unwritten lines in two banks, between writes and reads of others
    for (int k = 0; k < 8; k++) begin
      void'(few.add(1'b1, k, 32'h0040_0000 + 32'h800 * k, 4)); void'(few.add(1'b0, k, 32'h0040_0000 + 32'h800 * k, 4));
      void'(few.add(1'b0, k + 8, 32'h0080_0000 + 32'h800 * k, 2));
    end
    few.one_by_one = 1'b1;
    fork
      forever begin
        @(negedge clk_rst.clk);
        allow_unknown(cfg.probe.now.rvalid === 1'b1 && $isunknown(cfg.probe.now.rdata));
        unknown += int'(!cfg.axi.vif.checks_on && cfg.probe.now.rready === 1'b1);
      end
    join_none
    run_axi(few);
    wait_served();
    disable fork;
    allow_unknown(1'b0);
    `uvm_info("UNKNOWN", $sformatf("%0d beats with X", unknown), UVM_LOW)
    goals.hit("X stood on the data of a line that nobody has written", unknown == 16);
  endtask

  protected function void allow_unknown(bit on);
    cfg.axi.vif.checks_on = !on;
    env.axi.monitor.set_report_severity_id_override(UVM_ERROR, "AXI4_UNKNOWN", on ? UVM_INFO : UVM_ERROR);
  endfunction
endclass

// EN-07: the block is disabled and idle for more than ten intervals. The DRAM has had no ACTIVATE since its start, so it has nothing to keep (Q-15), and
// software resets it and starts it again before it uses it.
class t_long_idle extends ddr_mc_directed_test;
  `uvm_component_utils(t_long_idle)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = 125;                              // more than TRFC / 4 + 40
  endfunction

  virtual task body();
    ddr_mc_list_seq again = ddr_mc_list_seq::type_id::create("again");
    bit             refused;
    bit [31:0]      value;
    int             refreshes_before;
    goals.need("the block was idle for more than ten intervals, and then the DRAM was reset and started again");
    start_dram();
    disable_block();
    refreshes_before = refreshes();
    clk_rst.wait_cycles(10 * settings.trefi + 20);
    raw_access(1'b1, R_PINS, 32'h0, 4'hf, refused, value);
    if (refused) `uvm_error("PINS_REFUSED", "the block refused PINS while it is disabled and idle")
    clk_rst.wait_cycles(10);
    goals.hit("the block was idle for more than ten intervals, and then the DRAM was reset and started again", refreshes() == refreshes_before && !cfg.probe.now.phy_reset_n);
    start_dram();
    for (int k = 0; k < 8; k++) void'(again.add(1'(k < 4), k, 32'h2000 * (k % 4), 4));
    again.one_by_one = 1'b1;
    run_axi(again);
  endtask
endclass
