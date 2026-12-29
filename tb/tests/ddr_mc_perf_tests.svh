// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The measures of section 7.2, each by a class of its own, because the limits hold for bursts that nothing else disturbs. The
// C driver starts the DRAM at DDR4-1600, whose settings are the reset values. The lines that a test reads are written before
// the measurement, or the bus would carry X.
//
// A test gives its value to the monitor. The limit is in the item table, and the runners compare the two.
class ddr_mc_perf_test extends ddr_mc_base_test;
  axi4_mgr_item bursts[$];                             // of the measurement

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // The bursts, in the order in which they are offered. Those of one direction use the IDs 0 to 7 in turn
  virtual function void make();
  endfunction

  virtual function void results();
  endfunction

  protected function void add(bit write, int number, addr_t addr, int beats);
    axi4_mgr_item t = axi4_mgr_item::type_id::create("t");
    t.set(write, number % 8, addr, beats);
    if (write) t.choose_data();
    bursts.push_back(t);
  endfunction

  virtual task body();
    int reads, writes;
    make();
    start_dram();
    write_first();
    // The interval of the refresh begins anew with the enable, and every bank is closed after the disable
    disable_block();
    enable_block();
    foreach (bursts[n]) if (bursts[n].write) writes++; else reads++;
    env.perf.start(reads, writes);
    fork
      offer(1'b0);
      offer(1'b1);
    join
    wait_served();
    env.perf.stop();
    results();
  endtask

  // Every line that a read of the measurement touches
  protected virtual task write_first();
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    foreach (bursts[n]) if (!bursts[n].write) void'(fill.add(1'b1, n % 16, bursts[n].at.addr, bursts[n].beats()));
    if (fill.items.size() > 0) run_axi(fill);
    wait_served();
  endtask

  // The driver of the manager keeps up to 16 bursts of a direction, twice as many as the block takes. So the next address is
  // always there in time.
  protected virtual task offer(bit write);
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    foreach (bursts[n]) if (bursts[n].write == write) list.items.push_back(bursts[n]);
    if (list.items.size() > 0) run_axi(list);
  endtask
endclass

// The first row of section 7.2: a read of one line, with all banks closed
class t_read_latency extends ddr_mc_perf_test;
  `uvm_component_utils(t_read_latency)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void make();
    add(1'b0, 0, addr_t'($urandom_range(32'h3fff_ffff)) & ~addr_t'(15), 2);
  endfunction

  virtual function void results();
    env.perf.measure("read_latency", $sformatf("%0d", env.perf.latency_max), "cycles");
    env.perf.measure_all();
  endfunction
endclass

// The fourth row: reads and writes at the same time
class t_both_directions extends ddr_mc_perf_test;
  `uvm_component_utils(t_both_directions)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void make();
    for (int n = 0; n < 48; n++) begin
      add(1'b0, n, addr_t'(n * 128), 16);
      add(1'b1, n, addr_t'(32'h10_2000 + n * 128), 16);
    end
  endfunction

  virtual function void results();
    env.perf.measure("both_directions", $sformatf("%0d", env.perf.cycles()), "cycles");
    env.perf.measure_all();
  endfunction
endclass
