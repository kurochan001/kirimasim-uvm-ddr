// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The other measures of section 7.2: sequential reads, sequential writes, random reads, and the longest latency around a refresh.
// As in ddr_mc_perf_tests.svh, the item table has the limits, and a broken condition of section 7.1 is an error of the monitor.

// ddr_mc_list_seq keeps at most 16 bursts open and waits for the oldest of them, and with random rows the 15 others can end before it. Then
// the manager would offer nothing for some cycles, which breaks section 7.1. Here the driver holds up to 32.
virtual class ddr_mc_full_offer_test extends ddr_mc_perf_test;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    cfg.axi.max_reads = 32; cfg.axi.max_writes = 32;
  endfunction

  protected virtual task offer(bit write);
    ddr_mc_offer_seq all = ddr_mc_offer_seq::type_id::create("all");
    foreach (bursts[n]) if (bursts[n].write == write) all.items.push_back(bursts[n]);
    if (all.items.size() > 0) run_axi(all);
  endtask
endclass

// PERF-02, the second row of section 7.2: 64 reads of 16 beats, one after the other from the address 0 on
class t_sequential_reads extends ddr_mc_full_offer_test;
  `uvm_component_utils(t_sequential_reads)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void make();
    for (int n = 0; n < 64; n++) add(1'b0, n, addr_t'(n * 128), 16);
  endfunction

  virtual function void results();
    env.perf.measure("sequential_reads", $sformatf("%0d", env.perf.cycles()), "cycles");
    env.perf.measure_all();
  endfunction
endclass

// ... and the third row: the same bursts as writes
class t_sequential_writes extends ddr_mc_full_offer_test;
  `uvm_component_utils(t_sequential_writes)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void make();
    for (int n = 0; n < 64; n++) add(1'b1, n, addr_t'(n * 128), 16);
  endfunction

  virtual function void results();
    env.perf.measure("sequential_writes", $sformatf("%0d", env.perf.cycles()), "cycles");
    env.perf.measure_all();
  endfunction
endclass

// PERF-04, the fifth row: 256 reads of one line each, anywhere in the memory
class t_random_reads extends ddr_mc_full_offer_test;
  protected bit [7:0] banks;

  `uvm_component_utils(t_random_reads)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void make();
    repeat (256) add(1'b0, bursts.size(), random_line(), 2);
  endfunction

  virtual task body();
    goals.need("all banks were used");
    super.body();
  endtask

  // The memory has 1 GiB, and MAP has its reset value
  protected function addr_t random_line();
    return addr_t'($urandom_range(32'h3fff_ffff)) & ~addr_t'(15);
  endfunction

  protected function void look_at_banks();
    foreach (bursts[n]) begin
      place_t place = place_of(2'd1, bursts[n].at.addr);
      banks[{place.group, place.bank}] = 1'b1;
    end
    goals.hit("all banks were used", banks == '1);
  endfunction

  virtual function void results();
    look_at_banks();
    env.perf.measure("random_reads", $sformatf("%0d", env.perf.cycles()), "cycles");
    env.perf.measure_all();
  endfunction
endclass

// PERF-05, the last row: POSTPONE is 0, so each interval that ends makes the refresh urgent at once, and the reads that the block has
// just taken wait for it. The stream has more reads than four intervals can hold. They go to 512 lines, each written before.
class t_longest_latency extends t_random_reads;
  localparam int READS = 2600, INTERVALS = 4, LAST_CYCLES = 8;

  protected int taken_late, ends;

  `uvm_component_utils(t_longest_latency)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.postpone = 0;
  endfunction

  virtual function void make();
    addr_t lines[512];
    foreach (lines[n]) lines[n] = random_line();
    repeat (READS) add(1'b0, bursts.size(), lines[$urandom_range(511)], 2);
  endfunction

  virtual task body();
    goals.need("all banks were used"); goals.need("four refresh intervals ended"); goals.need("a read was taken in the last cycles before a refresh became urgent");
    make();
    start_dram();
    write_first();
    disable_block();
    fork watch_intervals(); join_none
    enable_block();
    env.perf.start(READS, 0, 1'b1);
    offer(1'b0);
    wait_served();
    env.perf.stop('{R_REFRESH});
    results();
  endtask

  // Each line that the stream reads, once
  protected virtual task write_first();
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    bit             seen[addr_t];
    foreach (bursts[n]) if (!seen.exists(bursts[n].at.addr)) begin
      seen[bursts[n].at.addr] = 1'b1;
      void'(fill.add(1'b1, n % 16, bursts[n].at.addr, 2));
    end
    run_axi(fill);
    wait_served();
  endtask

  // Section 5.8: the first interval begins at the edge that takes the enable, so the edge that ends an interval is known from
  // the ports alone. A read that is taken in one of the last cycles before it meets the closing of all banks and the whole TRFC.
  protected task watch_intervals();
    int cycle = 0, first = -1, late[$];
    int interval = account.interval;
    forever begin
      ddr_mc_ports_t s;
      @(cfg.probe.cb);
      cycle++;
      s = cfg.probe.cb.now;
      if (first >= 0 && (cycle - first) % interval == 0 && cycle != first) ends++;
      if (first >= 0 && s.arvalid && s.arready && interval - (cycle - first) % interval <= LAST_CYCLES) taken_late++;
      if (s.psel && s.penable && s.pready && !s.pslverr && s.pwrite && s.paddr == R_CTRL && s.pwdata[0]) first = cycle + 1;
    end
  endtask

  virtual function void results();
    look_at_banks();
    `uvm_info("INTERVALS", $sformatf("%0d intervals ended, %0d reads were taken in the last %0d cycles of one", ends, taken_late, LAST_CYCLES), UVM_LOW)
    goals.hit("four refresh intervals ended", ends >= INTERVALS && env.perf.refreshes >= INTERVALS);
    goals.hit("a read was taken in the last cycles before a refresh became urgent", taken_late > 0);
    env.perf.measure("longest_latency", $sformatf("%0d", env.perf.latency_max), "cycles");
    env.perf.measure_all();
  endfunction
endclass
