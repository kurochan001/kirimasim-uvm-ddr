// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Directed tests of the limits between commands (section 5.7). The two ddr_rules judge the distances.

// LIM-02: TFAW reaches across a disable and an enable. Before the block gives the control to software, it waits for TRC, TRP and
// TRFC alone (section 5.1), but section 5.7 holds for every command of its own. So TFAW is as long as it can be and the other
// limits are as short as they can be. The software turns the block off as soon as it has taken a few writes, and on again in the
// first cycle in which the block lets it, while the next writes wait at the port.
//
// The distance over the enable depends on the phase of the last ACTIVATE before it, and on how close the next ones follow. So
// the rounds take turns: up to four banks of one group, whose ACTIVATEs TRRD_L moves from phase to phase, and then four banks of
// both groups, 4 clocks apart. TRCD also goes from 4 to 7, because with 4 a WRITE takes the slot of the next ACTIVATE.
class t_faw_over_enable extends ddr_mc_base_test;
  protected int acts[$];                               // the slots of the last four ACTIVATEs
  protected int enables[$];                            // the number of changes of CTRL.ENABLE to 1 before each of them
  protected int rounds = 24, taken, enabled;
  protected int least = 1000;                          // the least distance of an ACTIVATE to the fourth before it, over an enable

  localparam int TFAW_MOST = 63;

  `uvm_component_utils(t_faw_over_enable)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = 0;                             // the bank group is A11 and the bank A13 to A12
    settings.trefi = 8191;                             // no refresh in the way
  endfunction

  virtual task body();
    limits_t shortest = device_limits(1600);
    goals.need("the fifth ACTIVATE came right at the end of TFAW, after an enable");
    start_dram();
    disable_block();
    // CL and CWL have to fit the mode registers, and 9 is also the least value of CWL
    shortest.trp = 4; shortest.tras = 16; shortest.trtp = 4; shortest.trc = 20; shortest.twr = 8; shortest.trfc = 64;
    shortest.trrd_s = 4; shortest.tfaw = TFAW_MOST; shortest.tccd_l = 4; shortest.twtr_s = 1; shortest.twtr_l = 1; shortest.trtw = 4;
    fork
      watch();
    join_none
    for (int k = 0; k < 16; k++) begin
      if (k > 0) disable_block();
      shortest.trcd = 4 + k / 4; shortest.trrd_l = 4 + k % 4;
      write_limits(shortest);
      rules.set_limits(shortest);                      // the DRAM of this test is as fast as the registers say
      enable_quickly();
      for (int n = 0; n < rounds; n++) one_round(n);
      enable_quickly();
      wait_served();
    end
    `uvm_info("TFAW", $sformatf("over an enable, the least distance of an ACTIVATE to the fourth one before it is %0d clocks", least), UVM_LOW)
    goals.hit("the fifth ACTIVATE came right at the end of TFAW, after an enable", least inside {[TFAW_MOST-3:TFAW_MOST+3]});
  endtask

  protected task one_round(int n);
    ddr_mc_list_seq few = ddr_mc_list_seq::type_id::create("few");
    int             goal;
    if (n % 2) add_writes(few, 4, 1'b1); else add_writes(few, $urandom_range(4, 1), 1'b0);
    goal = taken + few.items.size();
    fork
      run_axi(few);
    join_none
    // The writes of this round are at the port when the block is enabled
    if (n > 0) enable_quickly();
    while (taken < goal) clk_rst.wait_cycles(1);
    write_ctrl(1'b0);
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

  protected task write_ctrl(bit enable);
    bit        refused;
    bit [31:0] value;
    raw_access(1'b1, R_CTRL, 32'(enable), 4'hf, refused, value, 0);
  endtask

  // Section 4.3 refuses the change while STATUS.BUSY is 1, so the software tries again and again
  protected task enable_quickly();
    bit        refused = 1'b1;
    bit [31:0] value;
    cfg.apb.err_mode = APB_ERR_TO_SEQ;
    while (refused) raw_access(1'b1, R_CTRL, 32'h1, 4'hf, refused, value, 0);
    enabled++;
  endtask

  protected task watch();
    int cycle = 0;
    forever begin
      @(cfg.probe.cb);
      cycle++;
      if (cfg.probe.cb.now.awvalid && cfg.probe.cb.now.awready) taken++;
      for (int p = 0; p < 4; p++) if (!cfg.probe.cb.now.phy_cs_n[p] && !cfg.probe.cb.now.phy_act_n[p]) begin
        if (acts.size() == 4) begin
          int distance = 4 * cycle + p - acts[0];
          if (enables[0] != enabled && distance < least) least = distance;
          void'(acts.pop_front()); void'(enables.pop_front());
        end
        acts.push_back(4 * cycle + p); enables.push_back(enabled);
      end
    end
  endtask
endclass
