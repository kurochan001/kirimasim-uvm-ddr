// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// INIT-01: the C driver starts the DRAM, and 20 lines are written and read back. The two long waits are 1 us each here.
class t_start_1600 extends ddr_mc_base_test;
  `uvm_component_utils(t_start_1600)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    addr_t          lines[20];
    goals.need("the settings of the speed stand in TIM1"); goals.need("each line was read");
    start_dram();
    goals.hit("the settings of the speed stand in TIM1", env.scoreboard.register_value(R_TIM1) == (settings.speed == DDR4_2400 ? 32'h01a5_1238 : 32'h0118_0c27));
    foreach (lines[n]) begin
      lines[n] = addr_t'($urandom_range(32'h3fff_ffff)) & ~addr_t'(15);
      void'(list.add(1'b1, n % 16, lines[n], 2));
    end
    foreach (lines[n]) void'(list.add(1'b0, n % 16, lines[n], 2));
    foreach (lines[n]) if (n % 3 == 0) list.items[20 + n].address_wait = 5;
    // The reads go out after the last response, so each has to see what was written
    begin
      ddr_mc_list_seq reads = ddr_mc_list_seq::type_id::create("reads");
      repeat (20) reads.items.push_front(list.items.pop_back());
      run_axi(list);
      run_axi(reads);
      goals.hit("each line was read", reads.items.size() == 20 && reads.items[19].completed());
    end
  endtask
endclass

// INIT-02 begins in the same way at the other speed.
class t_start_2400 extends t_start_1600;
  protected bit [3:0] phases;                          // that have had a command

  `uvm_component_utils(t_start_2400)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.speed = DDR4_2400;
  endfunction

  // INIT-02 also wants 200 random bursts, and commands in each phase
  virtual task body();
    ddr_mc_traffic_seq traffic = ddr_mc_traffic_seq::type_id::create("traffic");
    goals.need("commands stood in each of the four phases");
    super.body();
    fork
      forever begin
        @(cfg.probe.cb);
        phases |= ~cfg.probe.cb.now.phy_cs_n;
      end
    join_none
    traffic.count = 200; traffic.longest = 8; traffic.spread(2, 2, 4);
    run_axi(traffic);
    goals.hit("commands stood in each of the four phases", phases == '1);
  endtask
endclass
