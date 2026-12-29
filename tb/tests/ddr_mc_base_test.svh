// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// What a test may ask or change of the models behind the block. The top module has the class that does it, because a class
// cannot name an instance.
virtual class ddr_mc_memory;
  pure virtual function logic [127:0] line(bit group, bit [1:0] bank, bit [15:0] row, bit [9:0] column);
  pure virtual function void set_phy_delay(int least, int most);      // cycles from the last slot of a line to its return
  pure virtual function void set_row_bits(int bits);                  // while the DRAM is in reset
  pure virtual function int reports();
  pure virtual function int seen(ddr_pkg::command_e command);         // since the last reset of the DRAM
  pure virtual function bit busy();
  pure virtual function void attach(bit on);                          // 0: no DRAM is at the pins. 1: a power-up
endclass

// ... and of the two checkers of the DRAM commands
virtual class ddr_mc_rules;
  pure virtual function void set_device(limits_t device, settings_t phy, settings_t pins);
  pure virtual function void set_limits(limits_t device);             // of the DRAM alone, while the block is idle
  pure virtual function void set_mode(int register, bit [13:0] value);    // software gives a mode register another value on purpose
  pure virtual function void switch_off(bit at_pins, rules_t rules);
  pure virtual function void set_switches(bit at_pins, rules_t on);
  pure virtual function rules_t switches(bit at_pins);
  pure virtual function rule_log log(bit at_pins);
endclass

// ... and of the inside of the block. A counter of 32 bits comes to its end after hours of simulation, so a test sets it near there. No
// port shows how many places of the queue are taken
virtual class ddr_mc_inner;
  pure virtual task set_counters(bit [31:0] value);                      // all five, while the block is idle. Takes three edges
  pure virtual function int queue_depth();
  pure virtual function int queue_most();                                // places taken at once, the most so far
endclass

// What the software of a test knows of the refresh. The DRAM needs one REFRESH for each tREFI, from its start on and whoever sends it (sections 5.8
// and 9.2), so this counts those of the block and those of software alike, where they stand at the PHY interface, up to the end of the
// work after a disable. Time counts in cycles, so the part of an interval that a disable cuts off is not lost, and not rounded up.
class ddr_mc_refresh_account extends uvm_component;
  uvm_analysis_imp #(ddr_mc_ports_t, ddr_mc_refresh_account) analysis_export;

  int           interval;                              // tREFI of the DRAM, in cycles
  protected int cycle, from, paid_until;               // the REFRESH commands so far are those of the time from `from` to `paid_until`
  protected int sent[$];                               // the cycles of the last 16

  `uvm_component_utils(ddr_mc_refresh_account)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    analysis_export = new("analysis_export", this);
  endfunction

  virtual function void write(ddr_mc_ports_t t);
    cycle++;
    if (t.phy_cs_n === 4'hf) return;
    for (int phase = 0; phase < 4; phase++) if (command_in(t, phase).kind == ddr_pkg::REFRESH) begin
      paid_until += interval;
      if (paid_until > cycle + interval) paid_until = cycle + interval;        // no more than one interval ahead of time counts
      sent.push_back(cycle);
      if (sent.size() > 16) void'(sent.pop_front());
    end
  endfunction

  // The DRAM is ready now
  function void start();
    from = cycle; paid_until = cycle;
  endfunction

  // The cycles for which no REFRESH has come yet, and those since the last one or since the start
  function int unpaid();
    return cycle - paid_until;
  endfunction

  function int since_last();
    return cycle - (sent.size() > 0 && sent[$] > from ? sent[$] : from);
  endfunction

  // Software may send one more. At most 16 may come in two intervals, and this leaves two of them to the block
  function bit has_room();
    return sent.size() < 14 || cycle - sent[sent.size()-14] > 2 * interval;
  endfunction
endclass

// TIM0 to TIM3 and LAT, as words to write
function automatic bit [31:0] limit_word(limits_t l, int number);
  case (number)
    0:       return 32'(l.trtp) << 24 | 32'(l.tras) << 16 | 32'(l.trp) << 8 | 32'(l.trcd);
    1:       return 32'(l.trfc) << 16 | 32'(l.twr) << 8 | 32'(l.trc);
    2:       return 32'(l.tccd_l) << 16 | 32'(l.tfaw) << 8 | 32'(l.trrd_l) << 4 | 32'(l.trrd_s);
    3:       return 32'(l.trtw) << 8 | 32'(l.twtr_l) << 4 | 32'(l.twtr_s);
    default: return 32'(l.cwl) << 8 | 32'(l.cl);
  endcase
endfunction

// The frame of every test: a reset, the steps of the test, and an end that waits for the last command and reads the counters.
// A test has its steps in body(). The settings of choose() hold before the environment is built.
class ddr_mc_base_test extends uvm_test;
  ddr_mc_env_cfg      cfg;
  ddr_mc_env          env;
  ddr_mc_sw_settings  settings;                        // for the C driver, the speed among them
  ddr_mc_memory       memory;
  ddr_mc_rules        rules;
  virtual clk_rst_if  clk_rst;
  tb_reg_ops          ops;
  tb_goals            goals;
  int                 longest_wait = 20000;            // cycles that a wait of this class takes before the test is stuck

  ddr_mc_refresh_account account;

  `uvm_component_utils(ddr_mc_base_test)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
  endfunction

  virtual task body();
  endtask

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg = ddr_mc_env_cfg::type_id::create("cfg");
    settings = ddr_mc_sw_settings::type_id::create("settings");
    ops = tb_reg_ops::type_id::create("ops");
    goals = tb_goals::type_id::create("goals");
    if (!uvm_config_db#(virtual clk_rst_if)::get(this, "", "clk_rst", clk_rst) || !uvm_config_db#(virtual apb_if)::get(this, "", "apb", cfg.apb.vif) ||
        !uvm_config_db#(virtual axi4_if)::get(this, "", "axi", cfg.axi.vif) || !uvm_config_db#(virtual irq_if)::get(this, "", "irq", cfg.irq.vif) ||
        !uvm_config_db#(virtual ddr_mc_probe_if)::get(this, "", "probe", cfg.probe) || !uvm_config_db#(ddr_mc_memory)::get(this, "", "memory", memory) ||
        !uvm_config_db#(ddr_mc_rules)::get(this, "", "rules", rules))
      `uvm_fatal("CFG", "the top module did not give every interface")
    cfg.clk_rst = clk_rst;
    cfg.axi.max_silence = 5000;                        // nine refreshes of the longest TRFC take about 2400 cycles
    choose();
    // Four clocks of the DRAM, of 1.25 ns or 0.833 ns (section 5.3)
    clk_rst.half = settings.speed == DDR4_2400 ? 1.666ns : 2.5ns;
    set_rules();
    uvm_config_db#(ddr_mc_env_cfg)::set(this, "env", "cfg", cfg);
    env = ddr_mc_env::type_id::create("env", this);
    account = ddr_mc_refresh_account::type_id::create("account", this);
    account.interval = settings.trefi >= 0 ? settings.trefi : settings.speed == DDR4_2400 ? 2340 : 1560;       // 7.8 us
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    env.sampler.ap.connect(account.analysis_export);
  endfunction

  // The checkers know the speed, the waits of the start that the test has made shorter, and the interval of the refresh. For the
  // DRAM of a test, tREFI is what the test writes into REFRESH, or the limits of the device would forbid a short interval.
  protected virtual function void set_rules();
    int        speed = settings.speed == DDR4_2400 ? 2400 : 1600;
    settings_t phy = phy_settings(speed), pins = pin_settings(speed);
    if (settings.power_up_ns >= 0) begin
      phy.reset_low_ps = 1000 * longint'(settings.power_up_ns); phy.cke_low_ps = phy.reset_low_ps;
      pins.reset_low_ps = phy.reset_low_ps; pins.cke_low_ps = phy.cke_low_ps;
    end
    if (settings.trefi >= 0) pins.trefi_ps = longint'(settings.trefi) * (settings.speed == DDR4_2400 ? 3332 : 5000);
    rules.set_device(device_limits(speed), phy, pins);
  endfunction

  // A block that hangs ends the test. Otherwise the software would go on, up to the limit of simulated time.
  virtual function void end_of_elaboration_phase(uvm_phase phase);
    if (env.axi.driver != null) env.axi.driver.set_report_id_action("AXI4_MGR_STUCK", UVM_DISPLAY | UVM_COUNT | UVM_EXIT);
  endfunction

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    reset_block(4);
    body();
    finish();
    phase.drop_objection(this);
  endtask

  virtual function void report_phase(uvm_phase phase);
    for (int at_pins = 0; at_pins < 2; at_pins++) begin
      rule_log log = rules.log(1'(at_pins));
      int      used = 0;
      string   unused = "";
      rule_e   rule;
      foreach (log.used[r]) if (log.used[r] > 0) used++; else begin rule = rule_e'(r); unused = {unused, " ", rule.name()}; end
      `uvm_info("RULES", $sformatf("ddr_rules at the %0s: %0d rules looked at, %0d reports, limits never met exactly:%0s", at_pins ? "pins" : "PHY interface",
        used, log.reports(), log.never_exact(limit_rules())), UVM_LOW)
      if (!at_pins) `uvm_info("UNUSED", $sformatf("rules that ddr_rules at the PHY interface never looked at:%0s", unused), UVM_LOW)
    end
    compare_distances(rules.log(1'b0));
    if (!env.coverage.at_rest()) `uvm_error("COVERAGE_OPEN", "the coverage takes bursts or requests for open at the end of the test")
    ops.report();
    goals.report();
  endfunction

  // The coverage of section 5.7 has distances of its own. Each limit that it saw met exactly has to be one that ddr_rules saw too. A REFRESH in the
  // last cycle of the test, or a command in the cycle of a reset, may be known to one of them alone
  protected function void compare_distances(rule_log log);
    static rule_e rows[ddr_mc_distances::PATHS] = '{TRCD, TRAS, TRC, TRC_REF, TRRD_L, TRRD_S, TFAW, TRP, TRP_REF, TRP_MRS, TCCD_L_RD, TCCD_S_RD, TCCD_L_WR, TCCD_S_WR,
                                                    TRTW, TWTR_L, TWTR_S, TRTP, TWR, TRFC};
    foreach (rows[p]) begin
      int here = int'(env.coverage.distances.near[p][0]), there = log.exact[rows[p]];
      int spare = env.coverage.resets - 1 + int'(rows[p] inside {TRC_REF, TRP_REF, TRFC});
      if (here > there + spare || there > here + spare)
        `uvm_error("DISTANCES", $sformatf("the coverage saw %s met exactly %0d times, ddr_rules %0d times", rows[p].name(), here, there))
    end
  endfunction

  // Steps --------------------------------------------------------------------------------------------------------------------

  // The reset of the block, which also resets the manager and the PHY (section 9.1)
  task reset_block(int edges = 1);
    clk_rst.reset(edges);
    env.regs.reset();
  endtask

  // The start of the DRAM with the C driver
  task start_dram();
    int error;
    memory.set_row_bits(settings.map_rows < 0 ? 16 : 14 + settings.map_rows);
    env.sw.start(settings, error);
    if (error != 0) `uvm_error("SW_START", $sformatf("the C driver ended with the error %h", error))
    account.start();
  endtask

  // Runs a sequence of the manager
  task run_axi(axi4_mgr_base_seq sequence_);
    sequence_.start(env.axi.sequencer);
  endtask

  // One transfer as it is given, with any offset and any strobes. The scoreboard says whether the block may refuse it, so the
  // agent is told to say nothing: a test that refuses on purpose sets cfg.apb.err_mode to APB_ERR_TO_SEQ. `idle` is the number of
  // cycles before the transfer, a random one if nobody gives it.
  task raw_access(bit write, bit [11:0] offset, bit [31:0] data, bit [3:0] strb, output bit refused, output bit [31:0] value, input int idle = -1);
    ddr_mc_sw_access access = ddr_mc_sw_access::type_id::create("access");
    access.set(write, offset, data, strb, idle >= 0 ? idle : $urandom_range(3) == 0 ? $urandom_range(6) : 0);
    access.start(env.apb.sequencer);
    refused = access.tr.slverr; value = access.tr.rdata;
  endtask

  // The REFRESH commands so far, of the block and of software
  function int refreshes();
    return env.scoreboard.commands.exists(ddr_pkg::REFRESH) ? env.scoreboard.commands[ddr_pkg::REFRESH] : 0;
  endfunction

  // The cycles of one interval, from the block itself: register_value() of the scoreboard is some cycles old
  task read_interval(output int interval);
    bit        refused;
    bit [31:0] value;
    raw_access(1'b0, R_REFRESH, 0, 4'hf, refused, value);
    interval = int'(value & 32'h1fff);
  endtask

  // Writes TIM0 to TIM3 and LAT, while the block is disabled and idle
  task write_limits(limits_t l);
    bit        refused;
    bit [31:0] value;
    for (int n = 0; n < 5; n++) begin
      raw_access(1'b1, R_TIM0 + 12'(4 * n), limit_word(l, n), 4'hf, refused, value);
      if (refused) `uvm_error("LIMITS", $sformatf("the block refused %h at the offset %h", limit_word(l, n), R_TIM0 + 12'(4 * n)))
    end
  endtask

  // The software enables or disables the block, and a disable waits until STATUS.BUSY is 0
  task enable_block();
    int error;
    env.sw.enable(error);
    if (error != 0) `uvm_error("SW_ENABLE", $sformatf("the C driver ended with the error %h", error))
  endtask

  task disable_block();
    int error;
    env.sw.disable_block(error);
    if (error != 0) `uvm_error("SW_DISABLE", $sformatf("the C driver ended with the error %h", error))
  endtask

  // Enables the block again after disable_block(), and before that sends the REFRESH commands that the DRAM needs (section 9.2). The
  // gap between two of them stays below 9 intervals of the DRAM (section 5.8), and no more refreshes than that wait. The block may take its
  // part of it once more: its first REFRESH can come as late as POSTPONE + 1 of its own intervals and 40 cycles after the enable. What
  // is left may stay unpaid, and software leaves it so at random. A REFRESH that is not due yet goes out only for the sake of the gap.
  task resume_block();
    int postpone, trefi, trfc, left, error;
    clk_rst.wait_cycles(ddr_mc_scoreboard::AHEAD + 1);                                                          // it may have to see the last access first
    trefi = int'(env.scoreboard.register_value(R_REFRESH) & 32'h1fff); postpone = int'(env.scoreboard.register_value(R_REFRESH) >> 16 & 7);
    trfc = int'(env.scoreboard.register_value(R_TIM1) >> 16);
    left = 9 * account.interval - (postpone + 1) * trefi - 40 - 20;                                             // 20 for the accesses until the enable
    // Below the time that one REFRESH takes nothing is won. A test with so short an interval has no load for that long after an enable
    if (left < trfc / 4 + 30) left = trfc / 4 + 30;
    forever begin
      bit needed = account.unpaid() > left || account.since_last() > left;
      if (!needed && (account.unpaid() < account.interval || $urandom_range(1))) break;
      if (account.has_room()) begin
        env.sw.refresh(settings.speed, 1, error, trfc);
        if (error != 0) `uvm_error("SW_REFRESH", $sformatf("the C driver ended with the error %h", error))
      end else if (needed) clk_rst.wait_cycles(1);
      else break;
    end
    enable_block();
  endtask

  // Until each burst has its answer and each request its command
  task wait_served();
    repeat (longest_wait) begin
      if (env.axi.monitor.open_bursts() == 0 && env.scoreboard.all_served()) return;
      clk_rst.wait_cycles(1);
    end
    `uvm_error("HANG", $sformatf("bursts or requests are open after %0d cycles", longest_wait))
  endtask

  // The end of every test. The counters are compared by the scoreboard when they are read (STAT-01).
  virtual task finish();
    bit [31:0] value;
    wait_served();
    clk_rst.wait_cycles(10);
    ops.read(env.regs.STATUS, value);
    ops.read(env.regs.STAT_RD, value);
    ops.read(env.regs.STAT_WR, value);
    ops.read(env.regs.STAT_ACT, value);
    ops.read(env.regs.STAT_REF, value);
    ops.read(env.regs.STAT_CYCLES, value);
    ops.read(env.regs.INT_STATUS, value);
    ops.read(env.regs.ERR_INFO, value);
    ops.read(env.regs.ERR_ADDR, value);
    clk_rst.wait_cycles(ddr_mc_scoreboard::AHEAD + 4);
  endtask
endclass
