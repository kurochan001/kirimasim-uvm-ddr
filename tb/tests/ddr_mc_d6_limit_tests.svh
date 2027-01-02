// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Step D6, LIM-06: limits that no real speed has. The DRAM of this test has the limits that the registers have, and its mode registers
// get the CL and CWL. Twenty settings with 200 bursts each: the shortest and the longest limits, some chosen ones, and random ones.
// Between settings come the cases in which a limit begins with an old value and is still under way after the change (section 5.7:
// each limit has the value of the time of its first command).
class t_any_limits extends ddr_mc_over_enable_test;
  protected ddr_mc_follow ports;
  protected limits_t      now;                         // what the registers and the DRAM have
  protected addr_t        rows[8];                     // one row in each bank, for the directed parts
  protected int           last_act = -1, last_refresh = -1;    // slots
  protected bit           after_enable;                // no ACTIVATE has come since the last enable
  protected int           over_trfc = -1, over_acts = 10000;   // clocks from the last REFRESH, and least clocks from the last ACTIVATE, to the first ACTIVATE after an enable
  protected int           last_four[$];                // the slots of the last ACTIVATEs
  protected bit           shorter;                     // the next write of TIM2 makes a TFAW of 63 shorter
  protected int           open_windows;                // such writes that came while the window of 63 was still open
  protected bit [13:0]    modes[3];

  protected int cl_codes[16] = '{9, 10, 11, 12, 13, 14, 15, 16, 18, 20, 22, 24, 23, 17, 19, 21};
  protected int cwl_codes[8] = '{9, 10, 11, 12, 14, 16, 18, 20};

  `uvm_component_utils(t_any_limits)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ports = new;
  endfunction

  virtual function void choose();
    super.choose();
    settings.map_mode = 0;
    settings.trefi = 600;                              // the longest TRFC takes 256 cycles, and section 5.8 asks for 40 more
    settings.postpone = $urandom_range(7);
  endfunction

  protected task follow();
    bit was_enabled = 1'b0;
    forever begin
      @(cfg.probe.cb);
      ports.step(cfg.probe.cb.now);
      if (ports.enabled && !was_enabled) after_enable = 1'b1;
      was_enabled = ports.enabled;
      if (shorter && cfg.probe.cb.now.psel && cfg.probe.cb.now.penable && cfg.probe.cb.now.pready && !cfg.probe.cb.now.pslverr && cfg.probe.cb.now.pwrite && cfg.probe.cb.now.paddr == R_TIM2) begin
        shorter = 1'b0;
        if (last_four.size() == 4 && 4 * ports.cycle < last_four[0] + 63) open_windows++;
      end
      foreach (ports.commands[n]) begin
        int slot = 4 * ports.cycle + ports.phases[n];
        if (ports.commands[n].kind == ddr_pkg::REFRESH) begin last_refresh = slot; after_enable = 1'b0; end
        if (ports.commands[n].kind == ddr_pkg::ACTIVATE) begin
          last_four.push_back(slot);
          if (last_four.size() > 4) void'(last_four.pop_front());
          if (after_enable) begin
            over_trfc = last_refresh >= 0 ? slot - last_refresh : -1;
            if (last_act >= 0 && slot - last_act < over_acts) over_acts = slot - last_act;
          end
          after_enable = 1'b0; last_act = slot;
        end
      end
    end
  endtask

  protected function int pick(int least, int most);
    case ($urandom_range(5))
      0:       return least;
      1:       return most;
      default: return $urandom_range(most, least);
    endcase
  endfunction

  protected function limits_t any();
    limits_t l = now;
    l.trcd = pick(4, 31); l.trp = pick(4, 31); l.tras = pick(16, 63); l.trtp = pick(4, 15); l.trc = pick(20, 127); l.twr = pick(8, 31); l.trfc = pick(64, 1023);
    l.trrd_s = pick(4, 15); l.trrd_l = pick(4, 15); l.tfaw = pick(16, 63); l.tccd_l = pick(4, 15); l.twtr_s = pick(1, 15); l.twtr_l = pick(1, 15);
    l.cl = cl_codes[$urandom_range(15)]; l.cwl = cwl_codes[$urandom_range(7)];
    l.trtw = pick(least_trtw(l), 31);
    return l;
  endfunction

  // Section 5.3: a smaller one lets the data of a READ and of a WRITE meet
  protected function int least_trtw(limits_t l);
    int least = int'(l.cl) - int'(l.cwl) + 6;
    return least < 4 ? 4 : least;
  endfunction

  protected function limits_t setting(int n);
    limits_t l = shortest();
    l.cl = 9; l.cwl = 9; l.trtw = 6;
    case (n)
      0: ;                                             // the first legal value of each field but TRTW
      1: begin                                         // and the last one of each
        l.trcd = 31; l.trp = 31; l.tras = 63; l.trtp = 15; l.trc = 127; l.twr = 31; l.trfc = 1023; l.trrd_s = 15; l.trrd_l = 15; l.tfaw = 63; l.tccd_l = 15;
        l.twtr_s = 15; l.twtr_l = 15; l.trtw = 31; l.cl = 24; l.cwl = 20;
      end
      2: begin l.cwl = 11; l.trtw = 4; end
      3: begin l.trc = 127; l.tras = 20; l.trp = 5; end
      4: begin l.trc = 20; l.tras = 63; l.trp = 31; end
      5: begin l.trrd_s = 15; l.trrd_l = 4; end
      6: begin l = any(); l.twtr_l = 15; l.twtr_s = 1; l.tras = 16; l.trtp = 4; end
      default: l = any();
    endcase
    return l;
  endfunction

  // MRS with TMOD after it (section 5.3). The block has to be idle
  protected task mode(int register, bit [13:0] value);
    bit        refused;
    bit [31:0] status;
    if (modes[register] == value) return;
    raw_access(1'b1, R_SW_CMD, 32'd12 << 20 | 32'(register) << 14 | 32'(value), 4'hf, refused, status);
    if (refused) `uvm_error("SW_REFUSED", "the block refused an MRS")
    rules.set_mode(register, value);
    modes[register] = value;
    do raw_access(1'b0, R_STATUS, 0, 4'hf, refused, status); while (status[0]);
  endtask

  // The block is idle
  protected task change(limits_t l);
    foreach (cl_codes[n]) if (cl_codes[n] == int'(l.cl)) mode(0, 14'h0200 | 14'(n >> 4 & 1) << 12 | 14'(n >> 1 & 7) << 4 | 14'(n & 1) << 2);
    foreach (cwl_codes[n]) if (cwl_codes[n] == int'(l.cwl)) mode(2, 14'(n) << 3);
    use_limits(l);
    now = l;
  endtask

  virtual task body();
    ddr_mc_traffic_seq traffic = ddr_mc_traffic_seq::type_id::create("traffic");
    ddr_mc_list_seq    fill = ddr_mc_list_seq::type_id::create("fill");
    rules_t            kept;
    goals.need("every limit had its first and its last legal value"); goals.need("TWTR_L was met exactly at 15"); goals.need("each limit was met exactly");
    goals.need("the enable came within a new and greater TRFC of the last REFRESH");
    goals.need("an ACTIVATE came within a new and greater TRFC of a REFRESH"); goals.need("an ACTIVATE came soon after an old and greater TRFC");
    goals.need("a TFAW of 63 was under way when software made it shorter");
    fork follow(); join_none                           // from the start, or it misses what the software writes
    start_dram();
    now = device_limits(1600);
    modes[0] = '1; modes[2] = '1;
    fork watch(); join_none
    disable_block();
    change(setting(0));
    enable_quickly();
    foreach (rows[b]) begin rows[b] = addr_t'($urandom_range(16'hffff)) << 14 | addr_t'(b) << 11; void'(fill.add(1'b1, b, rows[b], 16)); end
    run_axi(fill);
    for (int r = 0; r < 2; r++) for (int b = 0; b < 8; b++) traffic.patches.push_back((rows[b] ^ addr_t'(r) << 17) | 32'h400);
    traffic.patch_bytes = 64; traffic.longs = 0; traffic.longest = 8; traffic.count = 200;
    for (int n = 0; n < 20; n++) begin
      int before_it = rules.log(1'b0).exact[TWTR_L];
      if (n > 0) begin
        disable_block();
        change(setting(n));
        resume_quickly();
      end
      `uvm_info("LIMITS", $sformatf("setting %0d: %p", n, now), UVM_MEDIUM)
      run_axi(traffic);
      wait_served();
      write_then_read();
      if (now.twtr_l == 15) goals.hit("TWTR_L was met exactly at 15", rules.log(1'b0).exact[TWTR_L] > before_it);
    end
    goals.hit("every limit had its first and its last legal value");       // the settings 0 to 2, which did not end the test
    for (int n = 0; n < 6; n++) trfc_over_enable(n % 2 == 0);
    for (int n = 0; n < 24; n++) tfaw_over_enable(n);
    goals.hit("a TFAW of 63 was under way when software made it shorter", open_windows > 0);
    `uvm_info("OVER", $sformatf("software made TFAW shorter %0d times while the window of 63 was open. The least distance over an enable was %0d clocks from the last ACTIVATE to the next, and %0d from an ACTIVATE to the fourth one after it",
      open_windows, over_acts, least_acts), UVM_LOW)
    kept = limit_rules();
    kept[TRP_MRS] = 1'b0;                              // between two commands of software
    goals.hit("each limit was met exactly", rules.log(1'b0).never_exact(kept) == "");
  endtask

  // Enables the block, and first pays the refreshes that this DRAM needs
  protected task resume_quickly();
    resume_block();
    enabled++;
  endtask

  // The two follow each other in an open row, so nothing but TWTR_L keeps the READ waiting. The read comes while the WRITE is on its way
  protected task write_then_read();
    for (int n = 0; n < 6; n++) begin
      ddr_mc_list_seq open_it = ddr_mc_list_seq::type_id::create("open_it"), pair = ddr_mc_list_seq::type_id::create("pair");
      int             b = $urandom_range(7);
      axi4_mgr_item   r;
      void'(open_it.add(1'b0, 1, rows[b], 1));
      run_axi(open_it);
      wait_served();
      clk_rst.wait_cycles(20);
      void'(pair.add(1'b1, 2, rows[b] | 32'h10, 1));
      r = pair.add(1'b0, 3, rows[b] | 32'h20, 1);
      r.address_wait = n;
      run_axi(pair);
      wait_served();
    end
  endtask

  // The debt of a disabled block ends with a REFRESH. Its TRFC has the old value, and the new one is in the register when a write waits
  protected task trfc_over_enable(bit greater);
    limits_t        l = now;
    ddr_mc_list_seq few = ddr_mc_list_seq::type_id::create("few");
    bit             refused = 1'b1;
    int             refreshed, enabled_after;
    disable_block();
    l = setting(0); l.trfc = greater ? 64 : 1023;
    change(l);
    resume_quickly();
    repeat (2 * settings.trefi) if (ports.owed() < 1) clk_rst.wait_cycles(1);
    clk_rst.wait_cycles(2);
    write_ctrl(1'b0, refused);
    l.trfc = greater ? 1023 : 64;
    for (int n = 0; n < 8; n++) void'(few.add(1'b1, n, rows[n], 1));
    over_trfc = -1;
    fork run_axi(few); join_none
    quick_change(R_TIM1, 32'(l.trfc) << 16 | 32'(l.twr) << 8 | 32'(l.trc));
    rules.set_limits(l); now = l;
    refreshed = last_refresh;
    enable_quickly();
    while (!ports.enabled) clk_rst.wait_cycles(1);     // the follower sees an access one cycle after it
    enabled_after = 4 * ports.first - refreshed;
    clk_rst.wait_cycles(20);
    wait_served();
    `uvm_info("TRFC", $sformatf("TRFC was %0d and is %0d. After the last REFRESH the enable came at %0d clocks and the first ACTIVATE at %0d", greater ? 64 : 1023, l.trfc,
      enabled_after, over_trfc), UVM_LOW)
    if (greater) goals.hit("the enable came within a new and greater TRFC of the last REFRESH", enabled_after inside {[1:1022]});
    if (greater) goals.hit("an ACTIVATE came within a new and greater TRFC of a REFRESH", over_trfc inside {[64:1022]});
    else         goals.hit("an ACTIVATE came soon after an old and greater TRFC", over_trfc inside {[1023:1200]});
  endtask

  // As soon as STATUS.BUSY is 0
  protected task quick_change(bit [11:0] offset, bit [31:0] data);
    bit        refused = 1'b1;
    bit [31:0] value;
    repeat (longest_wait) if (refused) raw_access(1'b1, offset, data, 4'hf, refused, value, 0);
    if (refused) `uvm_error("HANG", "the block stays busy after a disable")
  endtask

  // Four ACTIVATEs with a TFAW of 63, a disable, and then a TFAW of 16. In half of the rounds TRRD is long then, so that another limit
  // could hide what is left of the window
  protected task tfaw_over_enable(int n);
    limits_t        l = setting(0);
    ddr_mc_list_seq first = ddr_mc_list_seq::type_id::create("first"), second = ddr_mc_list_seq::type_id::create("second");
    bit             refused;
    int             b = $urandom_range(7);
    l.tfaw = 63; l.trcd = 4 + n % 4;
    disable_block();
    change(l);
    resume_quickly();
    repeat (12 * settings.trefi) if (ports.owed() > 0 || ports.to_tick() < 200) clk_rst.wait_cycles(1);
    for (int k = 0; k < 4; k++) void'(first.add(1'(n / 2 % 2), k, rows[(b + 5 * k) % 8], 1));
    one_round(first, 1'b1);
    l.tfaw = n % 3 == 2 ? 63 : 16;
    if (n % 2) begin l.trrd_s = 15; l.trrd_l = 15; end
    for (int k = 4; k < 8; k++) void'(second.add(1'b1, k, rows[(b + 5 * k) % 8], 1));
    fork run_axi(second); join_none
    shorter = l.tfaw < 63;
    quick_change(R_TIM2, 32'(l.tccd_l) << 16 | 32'(l.tfaw) << 8 | 32'(l.trrd_l) << 4 | 32'(l.trrd_s));
    rules.set_limits(l); now = l;
    enable_quickly();
    clk_rst.wait_cycles(20);
    wait_served();
  endtask
endclass
