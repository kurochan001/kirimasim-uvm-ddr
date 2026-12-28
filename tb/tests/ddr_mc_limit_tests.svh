// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The limits between commands (section 5.7). The two ddr_rules judge the distances. The DRAM of these tests is as fast as the
// registers say: the checker at the pins gets the limits that the test writes, and the model of the DRAM has no limits.

// LIM-05: random limits at both speeds, three sets in one run, each with another share of reads. With
// the limits of a real device some rows of the table never decide: there TRC is TRAS + TRP, for example.
class t_limits extends ddr_mc_base_test;
  int unsigned bursts = 334;                           // for each set
  protected int part;                                  // the number of the set, from 0

  `uvm_component_utils(t_limits)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.speed = $urandom_range(1) ? DDR4_2400 : DDR4_1600;
    settings.map_mode = $urandom_range(2);
    settings.map_rows = $urandom_range(2);
    settings.postpone = $urandom_range(7);
    settings.max_pass = $urandom_range(3) == 0 ? $urandom_range(3) : 16;
    settings.trefi = $urandom_range(1000, 600);        // TRFC takes 256 cycles at the most, and each set takes longer than one interval
  endfunction

  virtual task body();
    int unsigned reads[3] = '{50, 11, 89};             // 1 to 1, 1 to 8 and 8 to 1
    goals.need("TRC was longer than TRAS and TRP together"); goals.need("a REFRESH came"); goals.need("the per-run minimum of exact limits was met");
    start_dram();
    reads.shuffle();
    for (part = 0; part < 3; part++) begin
      ddr_mc_traffic_seq traffic = ddr_mc_traffic_seq::type_id::create("traffic");
      limits_t           l = random_limits();
      goals.hit("TRC was longer than TRAS and TRP together", l.trc > l.tras + l.trp);
      disable_block();
      write_limits(l);
      rules.set_limits(l);
      `uvm_info("LIMITS", $sformatf("%0s %p", settings.speed.name(), l), UVM_LOW)
      resume_block();
      traffic.spread(settings.map_rows, 2, 4);
      traffic.count = bursts; traffic.longest = 4; traffic.singles = 25; traffic.longs = 0; traffic.reads = reads[part];
      traffic.late_address = 0; traffic.late_data = 0;
      shape(traffic);
      run_axi(traffic);
      wait_served();
    end
    goals.hit("a REFRESH came", env.scoreboard.commands.exists(ddr_pkg::REFRESH));
    goals.hit("the per-run minimum of exact limits was met", enough_met(rules.log(1'b0)));
  endtask

  // Take the same final sample as the RULES line, including commands during finish(). The per-run goal is unchanged.
  // check_ddr_limits.py combines the four tests by speed and path.
  virtual function void report_phase(uvm_phase phase);
    rule_log log = rules.log(1'b0);
    string counts = "";
    super.report_phase(phase);
    for (int r = int'(TRCD); r <= int'(TRFC); r++) begin
      rule_e path = rule_e'(r);
      counts = {counts, $sformatf(" %s=%0d", path.name(), log.exact[r])};
    end
    `uvm_info("EXACT", $sformatf("%s %s%s", get_type_name(), settings.speed.name(), counts), UVM_LOW)
  endfunction

  // For a test that needs other bursts in one of its three sets
  protected virtual function void shape(ddr_mc_traffic_seq traffic);
  endfunction

  // One run does not meet all 20 of them, but it has to meet most
  protected virtual function bit enough_met(rule_log log);
    return met(log, limit_rules()) >= 12;
  endfunction

  protected function int met(rule_log log, rules_t set);
    met = 0;
    foreach (log.exact[r]) if (set[r] && log.exact[r] > 0) met++;
  endfunction

  // One third of the limits are at an end of their range, and one third are those of the device
  protected function int choose_limit(int device, int least, int most);
    case ($urandom_range(5))
      0: return least;
      1: return most;
      2, 3: return device;
      default: return $urandom_range(most, least);
    endcase
  endfunction

  protected virtual function limits_t random_limits();
    limits_t l = device_limits(settings.speed == DDR4_2400 ? 2400 : 1600), d = l;
    l.trcd = choose_limit(d.trcd, 4, 31); l.trp = choose_limit(d.trp, 4, 31); l.tras = choose_limit(d.tras, 16, 63); l.trtp = choose_limit(d.trtp, 4, 15);
    l.twr = choose_limit(d.twr, 8, 31); l.trfc = choose_limit(d.trfc, 64, 1023);
    l.trc = part == 0 || $urandom_range(3) == 0 ? l.tras + l.trp + $urandom_range(20, 1) : choose_limit(d.trc, 20, 127);
    l.trrd_s = choose_limit(d.trrd_s, 4, 15); l.trrd_l = choose_limit(d.trrd_l, 4, 15); l.tfaw = choose_limit(d.tfaw, 16, 63); l.tccd_l = choose_limit(d.tccd_l, 4, 15);
    l.twtr_s = choose_limit(d.twtr_s, 1, 15); l.twtr_l = choose_limit(d.twtr_l, 1, 15);
    l.trtw = choose_limit(d.trtw, d.cl - d.cwl + 6, 31);                       // less would bring two drivers together on DQ (section 5.3)
    return l;
  endfunction
endclass

// LIM-01: each limit of one bank is met exactly. For each of them to decide in one set at least, TRC is the longest in the first set, TRAS in the
// second one, and in the third one both are as short as they can be, so that TRTP, TWR and TRP remain
class t_bank_limits extends t_limits;
  `uvm_component_utils(t_bank_limits)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  protected virtual function bit enough_met(rule_log log);
    return met(log, rules_t'(1) << TRCD | rules_t'(1) << TRAS | rules_t'(1) << TRC | rules_t'(1) << TRP | rules_t'(1) << TRTP | rules_t'(1) << TWR) == 6;
  endfunction

  protected virtual function limits_t random_limits();
    limits_t l = super.random_limits();
    case (part)
      1: begin l.trcd = $urandom_range(8, 4); l.twr = $urandom_range(12, 8); l.tras = $urandom_range(63, 45); l.trc = $urandom_range(l.tras + l.trp, 20); end
      2: begin l.tras = 16; l.trc = 20; end
      default: ;
    endcase
    return l;
  endfunction
endclass

// LIM-02: each limit between banks is met exactly. TFAW decides only when it is longer than four times TRRD
class t_rank_limits extends t_limits;
  `uvm_component_utils(t_rank_limits)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  protected virtual function bit enough_met(rule_log log);
    return met(log, rules_from(TRRD_L, TFAW) | rules_from(TCCD_L_RD, TWTR_S)) == 10;
  endfunction

  protected virtual function limits_t random_limits();
    limits_t l = super.random_limits();
    l.trrd_s = $urandom_range(5, 4); l.trrd_l = $urandom_range(7, 4); l.tfaw = $urandom_range(63, 36);
    l.trcd = $urandom_range(12, 4);
    if (part != 0) l.trc = $urandom_range(60, 20);
    return l;
  endfunction

  // TFAW decides when requests to five banks need another row. So the third set has short bursts to 64 rows
  protected virtual function void shape(ddr_mc_traffic_seq traffic);
    if (part != 2) return;
    traffic.patches.delete();
    traffic.patch_bytes = 64; traffic.longest = 2;
    traffic.spread(settings.map_rows, 8, 4);
  endfunction
endclass

// LIM-03: the limits around a REFRESH are met exactly. The refresh is urgent early and often, and TRC is longer than TRAS and TRP
// together, so that the path from the ACTIVATE decides in some rounds and that from the PRECHARGE in others
class t_refresh_limits extends t_limits;
  `uvm_component_utils(t_refresh_limits)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.postpone = 0;
    settings.trefi = $urandom_range(260, 200);
  endfunction

  protected virtual function bit enough_met(rule_log log);
    return met(log, rules_t'(1) << TRFC | rules_t'(1) << TRP_REF | rules_t'(1) << TRC_REF) == 3;
  endfunction

  protected virtual function limits_t random_limits();
    limits_t l = super.random_limits();
    l.trfc = $urandom_range(280, 64);
    l.trcd = 4; l.tras = 16; l.trtp = 4; l.twr = 8;
    l.trp = $urandom_range(20, 4);
    l.trc = part == 1 ? 40 : $urandom_range(127, 90);
    return l;
  endfunction
endclass

// What the tests over a quick disable and enable share. The software turns the block off as soon as it has taken a few bursts,
// and on again in the first cycle in which the block lets it, while the next bursts wait at the port.
//
// Before the block gives the control to software, it waits for TRC, TRP and TRFC alone (section 5.1), but section 5.7 holds for
// every command of its own.
virtual class ddr_mc_over_enable_test extends ddr_mc_base_test;
  protected int taken, enabled;                        // addresses that the block has taken, and changes of CTRL.ENABLE to 1
  protected int acts[$], act_enables[$];               // the slots of the last four ACTIVATEs, and `enabled` at each of them
  protected int columns[2] = '{-1, -1}, column_enables[2];                     // the last READ and the last WRITE
  // The least distances over an enable: ACTIVATE to the fourth one after it, WRITE to READ, and READ to WRITE
  protected int least_acts = 10000, least_turn[2] = '{10000, 10000};

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = 0;                             // the bank group is A11 and the bank A13 to A12
    settings.trefi = 8191;                             // no refresh in the way
    cfg.apb.err_mode = APB_ERR_TO_SEQ;
  endfunction

  protected function limits_t shortest();
    limits_t l = device_limits(1600);                  // CL and CWL have to fit the mode registers
    l.trcd = 4; l.trp = 4; l.tras = 16; l.trtp = 4; l.trc = 20; l.twr = 8; l.trfc = 64;
    l.trrd_s = 4; l.trrd_l = 4; l.tfaw = 16; l.tccd_l = 4; l.twtr_s = 1; l.twtr_l = 1; l.trtw = 4;
    return l;
  endfunction

  protected task use_limits(limits_t l);
    write_limits(l);
    rules.set_limits(l);
  endtask

  protected task write_ctrl(bit enable, output bit refused);
    bit [31:0] value;
    raw_access(1'b1, R_CTRL, 32'(enable), 4'hf, refused, value, 0);
  endtask

  // Section 4.3 refuses the change while STATUS.BUSY is 1, so the software tries again and again
  protected task enable_quickly();
    bit refused = 1'b1;
    repeat (longest_wait) if (refused) write_ctrl(1'b1, refused);
    if (refused) `uvm_error("HANG", "the block stays busy after a disable")
    enabled++;
  endtask

  // The bursts wait at the port when the block is enabled. It is disabled when it has taken them all
  protected task one_round(ddr_mc_list_seq few, bit is_enabled);
    int goal = taken + few.items.size();
    bit refused;
    fork
      run_axi(few);
    join_none
    if (!is_enabled) enable_quickly();
    repeat (longest_wait) if (taken < goal) clk_rst.wait_cycles(1);
    write_ctrl(1'b0, refused);
  endtask

  protected task watch();
    int cycle = 0;
    forever begin
      @(cfg.probe.cb);
      cycle++;
      taken += int'(cfg.probe.cb.now.awvalid && cfg.probe.cb.now.awready) + int'(cfg.probe.cb.now.arvalid && cfg.probe.cb.now.arready);
      for (int p = 0; p < 4; p++) begin
        command_t c = command_in(cfg.probe.cb.now, p);
        int       slot = 4 * cycle + p;
        case (c.kind)
          ddr_pkg::ACTIVATE: begin
            if (acts.size() == 4) begin
              if (act_enables[0] != enabled && slot - acts[0] < least_acts) least_acts = slot - acts[0];
              void'(acts.pop_front()); void'(act_enables.pop_front());
            end
            acts.push_back(slot); act_enables.push_back(enabled);
          end
          ddr_pkg::READ, ddr_pkg::WRITE: begin
            bit write = c.kind == ddr_pkg::WRITE;
            if (columns[!write] >= 0 && column_enables[!write] != enabled && slot - columns[!write] < least_turn[write]) least_turn[write] = slot - columns[!write];
            columns[write] = slot; column_enables[write] = enabled;
          end
          default: ;
        endcase
      end
    end
  endtask
endclass

// LIM-02: TFAW reaches across a disable and an enable. It is as long as it can be, and the other limits are as short as they can
// be. The distance over the enable depends on the phase of the last ACTIVATE before it, and on how close the next ones follow. So
// the rounds take turns: up to four banks of one group, whose ACTIVATEs TRRD_L moves from phase to phase, and then four banks of
// both groups, 4 clocks apart. TRCD also goes from 4 to 7, because with 4 a WRITE takes the slot of the next ACTIVATE.
class t_faw_over_enable extends ddr_mc_over_enable_test;
  protected int rounds = 24;

  localparam int TFAW_MOST = 63;

  `uvm_component_utils(t_faw_over_enable)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    limits_t l = shortest();
    goals.need("the fifth ACTIVATE came right at the end of TFAW, after an enable");
    start_dram();
    fork
      watch();
    join_none
    for (int k = 0; k < 20; k++) begin
      disable_block();
      l.trcd = 4 + (k / 4) % 4; l.trrd_l = 4 + k % 4;
      l.tfaw = k < 16 ? TFAW_MOST : $urandom_range(TFAW_MOST - 1, 48);
      use_limits(l);
      enable_quickly();
      for (int n = 0; n < rounds; n++) begin
        ddr_mc_list_seq few = ddr_mc_list_seq::type_id::create("few");
        if (n % 2) add_writes(few, 4, 1'b1); else add_writes(few, $urandom_range(4, 1), 1'b0);
        one_round(few, n == 0);
      end
      enable_quickly();
      wait_served();
      if (k == 15) begin
        `uvm_info("TFAW", $sformatf("over an enable, the least distance of an ACTIVATE to the fourth one before it is %0d clocks", least_acts), UVM_LOW)
        goals.hit("the fifth ACTIVATE came right at the end of TFAW, after an enable", least_acts inside {[TFAW_MOST-3:TFAW_MOST+3]});
      end
    end
  endtask

  // Writes to `count` banks, of both groups in turn or of one group
  protected function void add_writes(ddr_mc_list_seq few, int count, bit both_groups);
    int unsigned row = $urandom_range(16'hffff), first = $urandom_range(3), group = $urandom_range(1);
    for (int n = 0; n < count; n++) begin
      int unsigned bank = both_groups ? first + n / 2 : first + n;
      if (both_groups) group = 1 - group;
      void'(few.add(1'b1, $urandom_range(15), addr_t'(row) << 14 | addr_t'(bank % 4) << 12 | addr_t'(group) << 11 | addr_t'($urandom_range(127)) << 4, 1));
    end
  endfunction
endclass

// LIM-02: WRITE to READ and READ to WRITE across a disable and an enable. CWL, TWTR and TRTW are as long as they can be, and what
// the end of the work waits for, TWR, TRTP and TRP, is as short as it can be. Software sets the CWL in MR2, too.
class t_turn_over_enable extends ddr_mc_over_enable_test;
  protected int    rounds = 160;
  protected addr_t rows[8];                            // one row in each bank. Its first eight lines are written at the start

  localparam bit [13:0] MR2_CWL_20 = 14'h0038;

  `uvm_component_utils(t_turn_over_enable)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    limits_t        l = shortest();
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    bit             refused;
    bit [31:0]      value;
    goals.need("a READ after an enable followed a WRITE before it"); goals.need("a WRITE after an enable followed a READ before it");
    start_dram();
    disable_block();
    // MRS of MR2, with TMOD after it (section 5.3)
    raw_access(1'b1, R_SW_CMD, 32'd12 << 20 | 32'h8000 | 32'(MR2_CWL_20), 4'hf, refused, value);
    if (refused) `uvm_error("SW_REFUSED", "the block refused the MRS of MR2")
    rules.set_mode(2, MR2_CWL_20);
    repeat (100) begin
      raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value);
      if (!value[0]) break;
    end
    l.cwl = 20; l.twtr_s = 15; l.twtr_l = 15; l.trtw = 31;
    use_limits(l);
    enable_quickly();
    foreach (rows[b]) begin
      rows[b] = addr_t'($urandom_range(16'hffff)) << 14 | addr_t'(b) << 11;
      void'(fill.add(1'b1, b, rows[b], 16));
    end
    run_axi(fill);
    wait_served();
    fork
      watch();
    join_none
    for (int n = 0; n < rounds; n++) begin
      ddr_mc_list_seq few = ddr_mc_list_seq::type_id::create("few");
      int unsigned    bank = $urandom_range(7);
      repeat ($urandom_range(3, 1)) begin
        void'(few.add(1'(n % 2), $urandom_range(15), rows[bank] | addr_t'($urandom_range(7)) << 4, $urandom_range(2, 1)));
        if ($urandom_range(1)) bank = $urandom_range(7);
      end
      one_round(few, n == 0);
    end
    enable_quickly();
    wait_served();
    `uvm_info("TURN", $sformatf("over an enable, the least distance of a WRITE to the next READ is %0d clocks, the limit is %0d, and of a READ to the next WRITE %0d, the limit is %0d",
      least_turn[0], l.cwl + 4 + l.twtr_l, least_turn[1], l.trtw), UVM_LOW)
    goals.hit("a READ after an enable followed a WRITE before it", least_turn[0] < 10000);
    goals.hit("a WRITE after an enable followed a READ before it", least_turn[1] < 10000);
  endtask
endclass
