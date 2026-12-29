// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Step D6, the data at the PHY interface: the items PHY-02, PHY-04 and PHY-05.

// PHY-02: lines whose 16 bytes are all different, at random places. The test reads them from the DRAM model, and not through the block,
// and compares each byte with the place that sections 2.4 and 5.4 give it.
class t_write_bytes extends ddr_mc_watch_test;
  protected bit [3:0] phases;                          // that had a WRITE
  protected bit [1:0] groups;

  `uvm_component_utils(t_write_bytes)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2); settings.map_rows = $urandom_range(2);
  endfunction

  virtual function void look(ddr_mc_ports_t p);
    foreach (ports.commands[n]) if (ports.commands[n].kind == ddr_pkg::WRITE) begin phases[ports.phases[n]] = 1'b1; groups[ports.commands[n].group] = 1'b1; end
  endfunction

  virtual task body();
    goals.need("a WRITE came in each phase"); goals.need("lines of both bank groups were written");
    start_dram();
    for (int round = 0; round < 200 && (round < 24 || phases != '1); round++) begin
      ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes");
      bit             used[place_t];
      while (writes.items.size() < 8) begin
        addr_t        addr = addr_t'($urandom) & ((addr_t'(32'h1000_0000) << settings.map_rows) - 1) & ~addr_t'(15);
        axi4_mgr_item w;
        bit [7:0]     bytes[256];
        if (used.exists(place_of(2'(settings.map_mode), addr))) continue;
        used[place_of(2'(settings.map_mode), addr)] = 1'b1;
        foreach (bytes[k]) bytes[k] = 8'(k);
        bytes.shuffle();
        w = writes.add(1'b1, $urandom_range(15), addr, 2);
        foreach (w.data[n]) begin w.strb[n] = '1; for (int k = 0; k < 8; k++) w.data[n][8*k +: 8] = bytes[8*n + k]; end
      end
      run_axi(writes);
      wait_served();
      clk_rst.wait_cycles(20);                         // the data comes up to 20 clocks after the WRITE, and the PHY adds its own delay
      while (memory.busy()) clk_rst.wait_cycles(1);
      foreach (writes.items[n]) compare_columns(writes.items[n]);
    end
    goals.hit("a WRITE came in each phase", phases == '1);
    goals.hit("lines of both bank groups were written", groups == '1);
  endtask

  protected function void compare_columns(axi4_mgr_item w);
    place_t       at = place_of(2'(settings.map_mode), w.at.addr);
    logic [127:0] found = memory.line(at.group, at.bank, at.row, {at.column, 3'b000});
    for (int i = 0; i < 8; i++) begin
      bit [7:0] low = w.data[i / 4][16*(i % 4) +: 8], high = w.data[i / 4][16*(i % 4) + 8 +: 8];
      if (found[16*i +: 16] !== {high, low})
        `uvm_error("COLUMN", $sformatf("%s: the column %h + %0d of group %0d bank %0d row %h has %h, and the bytes %0d and %0d of the line are %h and %h",
          w.convert2string(), {at.column, 3'b000}, i, at.group, at.bank, at.row, found[16*i +: 16], 2 * i, 2 * i + 1, low, high))
    end
  endfunction
endclass

// PHY-04: the same bursts again and again, with other delays of the PHY. The reads go to lines that nobody writes meanwhile, so the test
// knows their data, and it reads the written lines at the end of each part. It measures the delays at the ports.
class t_phy_delays extends ddr_mc_watch_test;
  protected int       last_slots[$];                   // of the lines under way: the cycle with the last data slot
  protected int       sent, returned, last_return = -10;
  protected bit [16:0] seen;                           // the delays since the start of the part
  protected int       next_to;                         // returns in cycles that follow each other

  `uvm_component_utils(t_phy_delays)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
    settings.trefi = $urandom_range(1200, 600);
    cfg.axi.r_stall = $urandom_range(20); cfg.axi.b_stall = $urandom_range(20);
  endfunction

  virtual function void look(ddr_mc_ports_t p);
    int cl = int'(env.scoreboard.register_value(R_LAT) & 32'h1f);
    if (p.phy_rddata_valid === 1'b1) begin
      returned++;
      if (last_slots.size() == 0) `uvm_error("PHY_LINE", "the PHY returns a line, and no READ waits for one")
      else begin
        int delay = ports.cycle - last_slots.pop_front();
        if (delay inside {[1:16]}) seen[delay] = 1'b1;
      end
      if (ports.cycle == last_return + 1) next_to++;
      last_return = ports.cycle;
    end
    foreach (ports.served[n]) if (!ports.served[n].write) begin sent++; last_slots.push_back((ports.served[n].slot + cl + 3) / 4); end
  endfunction

  virtual task body();
    axi4_mgr_item plan[$];
    ddr_mc_mirror mirror = new;
    addr_t        kept = addr_t'($urandom) & 32'h3ffe_0000, written = kept ^ 32'h0101_0000;
    int           delays[4] = '{1, 2, 7, 16};
    foreach (delays[n]) goals.need($sformatf("lines came %0d cycles after their last slot", delays[n]));
    goals.need("lines came in cycles that follow each other"); goals.need("the delay changed from line to line");
    start_dram();
    begin
      ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
      for (int k = 0; k < 4; k++) begin void'(fill.add(1'b1, k, kept + addr_t'(k * 32'h3000), 256)); void'(fill.add(1'b1, k, written + addr_t'(k * 32'h3000), 256)); end
      run_axi(fill);
      mirror.write_all(fill);
    end
    repeat (150) begin
      ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
      bit             write = $urandom_range(99) < 40;
      int             beat = $urandom_range(255), beats = $urandom_range(3) == 0 ? $urandom_range(32, 9) : $urandom_range(8, 1);
      if (beat + beats > 256) beats = 256 - beat;
      plan.push_back(one.add(write, $urandom_range(15), (write ? written : kept) + addr_t'(32'h3000 * $urandom_range(3) + 8 * beat), beats));
      if ($urandom_range(3) == 0) plan[$].address_wait = $urandom_range(12);
    end
    for (int part = 0; part < 6; part++) begin
      ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list"), back = ddr_mc_list_seq::type_id::create("back");
      memory.set_phy_delay(part < 4 ? delays[part] : 1, part < 4 ? delays[part] : 16);
      seen = '0; sent = 0; returned = 0;
      foreach (plan[n]) begin
        axi4_mgr_item t = list.add(plan[n].write, plan[n].at.id, plan[n].at.addr, plan[n].beats());
        t.address_wait = plan[n].address_wait;
        if (t.write && part == 0) foreach (t.data[b]) plan[n].data[b] = t.data[b];
        if (t.write && part > 0) foreach (t.data[b]) t.data[b] = plan[n].data[b] ^ {8{8'(part)}};                // other data in each part, or a lost write would not show
      end
      run_axi(list);
      foreach (list.items[n]) if (list.items[n].write) mirror.write(list.items[n]);
      foreach (list.items[n]) if (!list.items[n].write) mirror.compare(list.items[n]);
      for (int k = 0; k < 4; k++) void'(back.add(1'b0, k, written + addr_t'(k * 32'h3000), 256));
      run_axi(back);
      mirror.compare_all(back);
      wait_served();
      if (sent != returned) `uvm_error("LINES", $sformatf("part %0d: %0d READs, and the PHY returned %0d lines", part, sent, returned))
      if (part < 4) goals.hit($sformatf("lines came %0d cycles after their last slot", delays[part]), seen == 17'(1) << delays[part]);
      else goals.hit("the delay changed from line to line", $countones(seen) >= 8);
      `uvm_info("DELAYS", $sformatf("part %0d: %0d lines, the delays %b", part, returned, seen[16:1]), UVM_LOW)
    end
    goals.hit("lines came in cycles that follow each other", next_to > 0);
  endtask
endclass

// PHY-05: reads without a gap and a delay of 16 cycles, and RREADY goes to 0 at a chosen distance after the first READ of the round. The
// manager is asked for it some cycles ahead, and the test measures the distance that this gave.
class t_stalled_buffer extends ddr_mc_watch_test;
  protected int     first_read = -1, last_read, address = -1, wanted, lead = 1, lag = 6;       // lag: from the first address to the first READ
  protected int     sent, returned, fell;
  protected bit     running, stalled, was_ready;
  protected bit [40:1] met;
  protected int     full;                              // rounds in which the block stopped with lines under way

  `uvm_component_utils(t_stalled_buffer)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = 1;                             // READs of one burst go to both groups, so one can come in each cycle
  endfunction

  virtual function void look(ddr_mc_ports_t p);
    bit reads = 1'b0;
    if (p.phy_rddata_valid === 1'b1) returned++;
    foreach (ports.served[n]) if (!ports.served[n].write) begin sent++; reads = 1'b1; end
    if (!running) return;
    if (address < 0 && p.arvalid && p.arready) address = ports.cycle;
    if (reads) begin
      if (first_read < 0) begin first_read = ports.cycle; lag = first_read - address; end
      last_read = ports.cycle;
    end
    if (address >= 0 && ports.cycle == address + lag + wanted - lead) cfg.axi.r_stall = 100;
    if (was_ready && !p.rready && !stalled) begin
      stalled = 1'b1;
      fell = ports.cycle;
    end
    was_ready = p.rready;
    // Requests to an open row wait, no refresh is due, and no READ has come for a while. The only reason left is the buffer
    if (stalled && first_read >= 0 && ports.cycle == last_read + 5 && sent > returned && ports.queue[0].size() > 0 && ports.is_open(ports.queue[0][0].place) && ports.owed() == 0) full++;
  endfunction

  virtual task body();
    ddr_mc_mirror   mirror = new;
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    addr_t          page = addr_t'($urandom) & 32'h3fff_e000;
    goals.need("RREADY went to 0 at each distance from 1 to 40 cycles"); goals.need("READ commands were under way when the buffer had no more room");
    start_dram();
    memory.set_phy_delay(16, 16);
    for (int k = 0; k < 2; k++) void'(fill.add(1'b1, k, page + addr_t'(2048 * k), 256));
    run_axi(fill);
    mirror.write_all(fill);
    for (int round = 0; round < 400 && met != '1; round++) begin
      ddr_mc_list_seq reads = ddr_mc_list_seq::type_id::create("reads");
      do wanted = $urandom_range(40, 1); while (met[wanted]);
      for (int k = 0; k < 8; k++) void'(reads.add(1'b0, k, page + addr_t'(256 * $urandom_range(15)), 16));
      // The row is open, and the next refresh is far away
      wait_served();
      while (ports.owed() > 0 || ports.to_tick() < 300 || !ports.is_open(place_of(1, page))) begin
        ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
        void'(one.add(1'b0, 0, page, 4));
        run_axi(one);
        wait_served();
      end
      clk_rst.wait_cycles(4);
      address = -1; first_read = -1; stalled = 1'b0; was_ready = 1'b0; sent = 0; returned = 0;
      running = 1'b1;
      fork
        run_axi(reads);
        begin
          wait (stalled);
          clk_rst.wait_cycles(60);
          cfg.axi.r_stall = 0;
        end
      join
      running = 1'b0;
      if (fell - first_read inside {[1:40]}) met[fell-first_read] = 1'b1;
      lead += fell - first_read - wanted;              // the next round is right
      wait_served();
      mirror.compare_all(reads);
      if (sent != returned) `uvm_error("LINES", $sformatf("%0d READs, and the PHY returned %0d lines", sent, returned))
    end
    `uvm_info("STALLED", $sformatf("distances %b, %0d times the block stopped with lines under way", met, full), UVM_LOW)
    goals.hit("RREADY went to 0 at each distance from 1 to 40 cycles", met == '1);
    goals.hit("READ commands were under way when the buffer had no more room", full > 0);
  endtask
endclass
