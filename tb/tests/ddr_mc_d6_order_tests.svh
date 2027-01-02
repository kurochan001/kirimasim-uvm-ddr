// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Step D6, the order of the requests and the reasons of the commands: the items ORD-03 to ORD-05, CMD-02 and CMD-05. The scoreboard
// judges each command and each beat in them too. ORD-02 has its test in ddr_mc_axi_tests.svh.

// ORD-03: a read of a line, and a write to it at a chosen distance from the handshake of the last beat. The test measures the distance
// in each round and corrects the wait of the next one. A read of another row of the bank, right behind the first read, closes the
// row in every other round. The PHY returns the lines late, so that there is time for this.
class t_write_after_read extends ddr_mc_watch_test;
  protected addr_t    line;
  protected bit       row_open;                        // at the address of the write
  protected string    goal_names[4] = '{"in the cycle of the last beat", "1 cycle after it", "5 cycles after it", "while the read was under way"};

  `uvm_component_utils(t_write_after_read)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
  endfunction

  virtual function void look(ddr_mc_ports_t p);
    if (p.awvalid && p.awready && p.awid == 8) row_open = ports.is_open(place_of(2'(settings.map_mode), line));
  endfunction

  protected function string goal_name(int k);
    return $sformatf("the write came %0s, with the row %0s", goal_names[k%4], k < 4 ? "open" : "closed");
  endfunction

  virtual task body();
    ddr_mc_mirror   mirror = new;
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    addr_t          page = addr_t'($urandom) & 32'h3fff_f000;
    int             wanted[4] = '{0, 1, 5, -1}, wait_for[8] = '{default: 30};
    bit [7:0]       met;
    int             news = 0;
    for (int k = 0; k < 8; k++) goals.need(goal_name(k));
    start_dram();
    memory.set_phy_delay(10, 10);
    void'(fill.add(1'b1, 0, page, 128)); void'(fill.add(1'b1, 0, page ^ 32'h4_0000, 128));
    run_axi(fill);
    mirror.write_all(fill);
    line = page;
    for (int round = 0; round < 400 && (round < 80 || met != '1); round++) begin
      ddr_mc_list_seq before_it = ddr_mc_list_seq::type_id::create("before_it"), reads = ddr_mc_list_seq::type_id::create("reads"), one = ddr_mc_list_seq::type_id::create("one");
      axi4_mgr_item   r, w;
      int             k = round % 8, distance;
      bit [127:0]     old, now, seen;
      // The line of the last round with its new content, and the line of this one with its old content. Both open the row
      void'(before_it.add(1'b0, 0, line, 2));
      line = page + addr_t'(16 * $urandom_range(63));
      void'(before_it.add(1'b0, 1, line, 2));
      run_axi(before_it);
      mirror.compare_all(before_it);
      old = {before_it.items[1].data[1], before_it.items[1].data[0]};
      r = reads.add(1'b0, 9, line, 2);
      if (k >= 4) void'(reads.add(1'b0, 10, line ^ 32'h4_0000, 1));
      w = one.add(1'b1, 8, line, 2);
      w.address_wait = wait_for[k]; w.data_wait = 0;
      if (round & 8) begin foreach (w.strb[n]) w.strb[n] = strb_t'($urandom); w.strb[0][3] = 1'b1; w.strb[1][3] = 1'b1; end
      fork
        run_axi(reads);
        run_axi(one);
      join
      wait_served();
      distance = int'(w.address_cycle) - int'(r.last_cycle);
      now = old;
      foreach (w.data[n]) for (int b = 0; b < 8; b++) if (w.strb[n][b]) now[64*n + 8*b +: 8] = w.data[n][8*b +: 8];
      seen = {r.data[1], r.data[0]};
      if (seen !== old && (distance >= 0 || seen !== now))
        `uvm_error("WRITE_AFTER_READ", $sformatf("the write came %0d cycles after the last beat, and the read has %h. Before the write the line had %h, and after it %h", distance, seen, old, now))
      if (seen === now) news++;
      if ((k % 4 == 3 ? distance < 0 && w.address_cycle > r.address_cycle : distance == wanted[k%4]) && row_open == (k < 4)) met[k] = 1'b1;
      mirror.write(w);
      wait_for[k] += (k % 4 == 3 ? -int'($urandom_range(k < 4 ? 20 : 7, 1)) : wanted[k%4]) - distance;
      if (wait_for[k] < 0) wait_for[k] = 0;
    end
    for (int k = 0; k < 8; k++) goals.hit(goal_name(k), met[k]);
    `uvm_info("NEWS", $sformatf("%0d reads had the value of the write that came behind them", news), UVM_LOW)
  endtask
endclass

// ORD-04: eight bursts to the same two lines, each with another ID and with holes in its strobes. The manager takes no response until
// all eight are outstanding.
class t_same_line_writes extends ddr_mc_watch_test;
  protected int round_first = -1;                      // the writes before this round, -1 outside one
  protected int taken;

  `uvm_component_utils(t_same_line_writes)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
  endfunction

  virtual function void look(ddr_mc_ports_t p);
    if (round_first < 0) return;
    if (ports.outstanding[1] == 8 && taken == 8) begin goals.hit("8 bursts to one line were outstanding"); cfg.axi.b_stall = 0; end
    if (p.awvalid && p.awready) taken++;
  endfunction

  virtual task body();
    ddr_mc_mirror   mirror = new;
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    addr_t          page = addr_t'($urandom) & 32'h3fff_f000;
    goals.need("8 bursts to one line were outstanding");
    start_dram();
    void'(fill.add(1'b1, 0, page, 256));
    run_axi(fill);
    mirror.write_all(fill);
    for (int round = 0; round < 60; round++) begin
      ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes"), look_at = ddr_mc_list_seq::type_id::create("look_at");
      addr_t          lines = page + addr_t'(16 * $urandom_range(126));
      int             ids[16];
      foreach (ids[n]) ids[n] = n;
      ids.shuffle();
      // From one of the two beats of the first line to one of those of the second
      for (int n = 0; n < 8; n++) begin
        int           from = $urandom_range(1), to = $urandom_range(3, 2);
        axi4_mgr_item w = writes.add(1'b1, ids[n], lines + addr_t'(8 * from), to - from + 1);
        foreach (w.strb[b]) w.strb[b] = strb_t'($urandom | (n == 0 ? 0 : $urandom));
        w.data_wait = $urandom_range(3) == 0 ? $urandom_range(6) : 0;
      end
      taken = 0; round_first = 0;
      cfg.axi.b_stall = 100;
      run_axi(writes);
      round_first = -1;
      cfg.axi.b_stall = 0;
      mirror.write_all(writes);                        // the addresses go out in this order
      void'(look_at.add(1'b0, 0, lines, 4));
      run_axi(look_at);
      mirror.compare_all(look_at);
    end
  endtask
endclass

// ORD-05: 2000 bursts to eight lines, which lie in two rows of two banks. Then two writes to two lines, and two reads of them in the
// other order. A read of the second line that sees its write comes behind both writes, so the other read has to see the first one.
class t_same_lines extends ddr_mc_watch_test;
  `uvm_component_utils(t_same_lines)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = 1;                             // each second line is in the other bank group
    settings.max_pass = $urandom_range(20);
    cfg.axi.r_stall = $urandom_range(30); cfg.axi.b_stall = $urandom_range(30);
  endfunction

  virtual function void look(ddr_mc_ports_t p);
    place_t places[$];
    if (p.arvalid && p.arready) begin
      ports.lines_of(p.araddr, p.arlen, p.arsize, p.arburst, places);
      foreach (places[n]) if (ports.find(1'b1, places[n], 1'b1) >= 0) goals.hit("a read was taken while a write to its line was waiting");
    end
    if (p.awvalid && p.awready) begin
      ports.lines_of(p.awaddr, p.awlen, p.awsize, p.awburst, places);
      foreach (places[n]) if (ports.find(1'b0, places[n], 1'b1) >= 0) goals.hit("a write was taken while a read of its line was waiting");
    end
  endfunction

  virtual task body();
    ddr_mc_traffic_seq traffic = ddr_mc_traffic_seq::type_id::create("traffic");
    addr_t             patch = addr_t'($urandom) & 32'h3fff_bfc0;
    goals.need("a read was taken while a write to its line was waiting"); goals.need("a write was taken while a read of its line was waiting");
    goals.need("the read of the second line had its old value"); goals.need("the read of the second line had its new value");
    start_dram();
    traffic.patches.push_back(patch); traffic.patches.push_back(patch | 32'h4000);
    traffic.patch_bytes = 64; traffic.longs = 0; traffic.longest = 8; traffic.count = 2000;
    run_axi(traffic);
    crossed_pairs(patch);
  endtask

  protected task crossed_pairs(addr_t patch);
    logic [63:0] old[2];
    for (int round = 0; round < 80; round++) begin
      ddr_mc_list_seq first = ddr_mc_list_seq::type_id::create("first"), writes = ddr_mc_list_seq::type_id::create("writes"), reads = ddr_mc_list_seq::type_id::create("reads");
      int             a = $urandom_range(7), b = ($urandom_range(7, 1) + a) % 8;
      addr_t          lines[2];
      bit             new_a, new_b;
      lines[0] = patch | addr_t'(a % 4 * 16) | (a >= 4 ? 32'h4000 : 0);
      lines[1] = patch | addr_t'(b % 4 * 16) | (b >= 4 ? 32'h4000 : 0);
      for (int n = 0; n < 2; n++) void'(first.add(1'b0, n, lines[n], 1));
      run_axi(first);
      for (int n = 0; n < 2; n++) old[n] = first.items[n].data[0];
      for (int n = 0; n < 2; n++) begin
        axi4_mgr_item w = writes.add(1'b1, 4 + n, lines[n], 1);
        w.data[0] = ~old[n] ^ 64'($urandom_range(255)); w.strb[0] = '1;
      end
      void'(reads.add(1'b0, 9, lines[1], 1)); void'(reads.add(1'b0, 10, lines[0], 1));
      reads.items[0].address_wait = round % 16; reads.items[1].address_wait = $urandom_range(2) == 0 ? $urandom_range(3) : 0;
      fork
        run_axi(writes);
        run_axi(reads);
      join
      new_b = reads.items[0].data[0] === writes.items[1].data[0]; new_a = reads.items[1].data[0] === writes.items[0].data[0];
      if (!new_b && reads.items[0].data[0] !== old[1] || !new_a && reads.items[1].data[0] !== old[0])
        `uvm_error("CROSSED_VALUE", $sformatf("round %0d: the reads have %h and %h, and neither is the old or the new value", round, reads.items[0].data[0], reads.items[1].data[0]))
      if (new_b && !new_a)
        `uvm_error("CROSSED", $sformatf("round %0d: the read of %h saw the second write, and the read of %h after it did not see the first one", round, lines[1], lines[0]))
      goals.hit("the read of the second line had its old value", !new_b);
      goals.hit("the read of the second line had its new value", new_b);
      wait_served();
    end
  endtask
endclass

// CMD-02: one bank stays open for more than 1000 cycles, first while the block is idle and then while other banks have work. Its row is
// used again after both, and at last another row takes its place. The scoreboard asks for a reason at each PRECHARGE and ACTIVATE.
class t_open_rows extends ddr_mc_watch_test;
  protected int since[8];                              // the cycle of the last ACTIVATE of each bank
  protected bit loaded;                                // other banks have work

  `uvm_component_utils(t_open_rows)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
    settings.trefi = 4000; settings.postpone = 0;      // a refresh closes the banks, and none is due for so long
  endfunction

  virtual function void look(ddr_mc_ports_t p);
    foreach (ports.commands[n]) begin
      command_t c = ports.commands[n];
      int       bank = int'({c.group, c.bank}), held = ports.cycle - since[bank];
      if (c.kind == ddr_pkg::ACTIVATE) since[bank] = ports.cycle;
      if (c.kind == ddr_pkg::READ && held > 1000) goals.hit(loaded ? "a row was used after 1000 cycles with work in other banks" : "a row was used after 1000 cycles without work");
      if (c.kind == ddr_pkg::PRECHARGE && held > 1000) goals.hit("another row took the bank after more than 1000 cycles");
    end
  endfunction

  virtual task body();
    addr_t page = addr_t'($urandom) & 32'h3fff_0000;
    goals.need("a row was used after 1000 cycles without work"); goals.need("a row was used after 1000 cycles with work in other banks");
    goals.need("another row took the bank after more than 1000 cycles");
    start_dram();
    for (int round = 0; round < 3; round++) begin
      addr_t          other_banks[$];
      ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
      place_t         home = place_of(2'(settings.map_mode), page);
      int             from;
      for (int k = 0; k < 8; k++) void'(fill.add(1'b1, k, page + addr_t'(k << 11), 32));
      void'(fill.add(1'b1, 8, page ^ 32'h4_0000, 2));
      run_axi(fill);
      wait_served();
      // The banks of all lines written above but the one of `page`
      for (int k = 0; k < 8; k++) for (int n = 0; n < 16; n++) begin
        place_t at = place_of(2'(settings.map_mode), page + addr_t'(k << 11) + addr_t'(16 * n));
        if ({at.group, at.bank} != {home.group, home.bank}) other_banks.push_back(page + addr_t'(k << 11) + addr_t'(16 * n));
      end
      from = ports.refreshes;
      while (ports.refreshes == from) clk_rst.wait_cycles(1);
      read_one(page);
      clk_rst.wait_cycles(1050 + $urandom_range(100));
      loaded = 1'b0;
      read_one(page);
      from = ports.cycle;
      while (ports.cycle < from + 1100) begin
        ddr_mc_list_seq work = ddr_mc_list_seq::type_id::create("work");
        repeat (32) void'(work.add(1'b0, $urandom_range(15), other_banks[$urandom_range(other_banks.size() - 1)], 1));
        run_axi(work);
      end
      loaded = 1'b1;
      read_one(page);
      read_one(page ^ 32'h4_0000);
      page = page ^ addr_t'($urandom_range(7) << 11) ^ 32'h10_0000;
    end
  endtask

  protected task read_one(addr_t addr);
    ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
    void'(one.add(1'b0, 3, addr, 1));
    run_axi(one);
    wait_served();
  endtask
endclass

// CMD-05: random traffic with MAX_PASS 0 all the time
class t_in_order extends ddr_mc_goal_test;
  protected ddr_mc_follow ports;

  `uvm_component_utils(t_in_order)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ports = new;
  endfunction

  virtual function void choose();
    super.choose();
    settings.max_pass = 0;
  endfunction

  virtual task body();
    goals.need("a request to an open row stood behind one to a closed row");
    super.body();
  endtask

  protected virtual function void shape(ddr_mc_traffic_seq traffic);
    traffic.patches.delete();
    traffic.spread(settings.map_rows, 3, 4);
  endfunction

  // That of the class above without the writes to SCHED
  protected virtual task something_of_software();
    bit        refused;
    bit [31:0] value;
    randcase
      4: raw_access(1'b0, 12'(4 * $urandom_range('h19)), 0, 4'hf, refused, value);
      1: begin
        control.get(1);
        disable_block();
        clk_rst.wait_cycles($urandom_range(200));
        resume_block();
        control.put(1);
      end
    endcase
  endtask

  virtual function void look(ddr_mc_ports_t p);
    ports.step(p);
    foreach (ports.served[n]) if (ports.served[n].older != 0)
      `uvm_error("OUT_OF_ORDER", $sformatf("a %0s of row %h passed %0d older requests of its direction", ports.served[n].write ? "WRITE" : "READ", ports.served[n].request.place.row, ports.served[n].older))
    for (int d = 0; d < 2; d++) if (ports.queue[d].size() > 1 && ports.queue[d][1].waits && !ports.is_open(ports.queue[d][0].place) && ports.is_open(ports.queue[d][1].place))
      goals.hit("a request to an open row stood behind one to a closed row");
  endfunction
endclass

// CMD-04 with long counts: writes to another row wait while reads of the open rows pass them, until each write has been passed as often as
// MAX_PASS allows, up to 255 times. t_passes has 40 bursts in its streams and ends at 16 passes or a little more.
// - The reads begin after the responses of the writes, so they stand behind them in the order of section 5.5. The passes of one direction alone
//   do not get so far: each direction of the block has room for 16 lines, and a request that waits keeps its place.
// - A row stays open only while a request to it waits. Older writes to the open rows hold them open, with a long TWR, until the first read is
//   there. Then TCCD_L leaves the block the time to bring the next read before the bank may close.
// - In a round with one bank, seven writes wait. They and one read fill the eight places of the queue.
// - In a round with two banks, six writes lie in both by turns. When one of them has its command, the row of the reads is still open in the
//   bank of the next one. So that one would be passed again if its count were too small then.
// The refresh stays away: each round begins with an enable, and the interval is longer than a round.
class t_most_passes extends ddr_mc_watch_test;
  protected int    passes[int];                        // by the number of a write that waits
  protected int    counts[$];                          // of the writes to the other row, when they got their commands
  protected bit    reading;                            // the responses of the writes have come
  protected addr_t row;                                // of the reads. That of the writes differs in its highest bit

  `uvm_component_utils(t_most_passes)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = 1;
    settings.trefi = 6000; settings.postpone = 7;
  endfunction

  virtual function void look(ddr_mc_ports_t p);
    foreach (ports.served[n]) begin
      int number = ports.served[n].request.number;
      foreach (ports.queue[1][k]) if (ports.served[n].write ? ports.queue[1][k].number < number : reading) begin
        int waits = ports.queue[1][k].number;
        passes[waits] = (passes.exists(waits) ? passes[waits] : 0) + 1;
      end
      if (!ports.served[n].write) continue;
      if (reading) counts.push_back(passes.exists(number) ? passes[number] : 0);
      passes.delete(number);
    end
  endfunction

  protected function string goal(bit two_banks, bit longest);
    return $sformatf("%0s was passed %0s", two_banks ? "each of six writes to two banks" : "each of seven writes to one bank", longest ? "255 times" : "as often as a MAX_PASS of 128 to 254 allows");
  endfunction

  virtual task body();
    limits_t l = device_limits(1600);
    for (int b = 0; b < 2; b++) for (int k = 0; k < 2; k++) goals.need(goal(1'(b), 1'(k)));
    row = addr_t'($urandom_range(16'h7fff)) << 14;
    start_dram();
    disable_block();
    l.twr = 31; l.trtp = 15; l.tccd_l = 15;
    write_limits(l);
    rules.set_limits(l);
    resume_block();
    for (int n = 0; n < 4; n++) one_round(1'(n % 2), n < 2 ? 255 : $urandom_range(254, 128));
  endtask

  protected task one_round(bit two_banks, int most);
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill"), writes = ddr_mc_list_seq::type_id::create("writes"), reads = ddr_mc_list_seq::type_id::create("reads");
    int             wait_for = two_banks ? 6 : 7;
    bit             refused, all = 1'b1;
    bit [31:0]      value;
    disable_block();
    raw_access(1'b1, R_SCHED, 32'(most), 4'hf, refused, value);
    if (refused) `uvm_error("SCHED_REFUSED", "the block refused MAX_PASS while it is disabled")
    raw_access(1'b1, R_MAP, 32'(2 << 4) | 32'(two_banks), 4'hf, refused, value);       // map 0: 2 KiB in one bank. Map 1: two banks by turns
    if (refused) `uvm_error("MAP_REFUSED", "the block refused a new map while it is disabled")
    resume_block();
    void'(fill.add(1'b1, 0, row, 256));
    run_axi(fill);
    wait_served();
    for (int k = 0; k < (two_banks ? 6 : 2); k++) void'(writes.add(1'b1, 0, row + addr_t'(16 * k), 1));
    for (int k = 0; k < wait_for; k++) void'(writes.add(1'b1, 1, row + 32'h2000_0000 + addr_t'(16 * k), 1));
    run_axi(writes);
    // Two lines with two beats, so that AXI can bring a request in each cycle. More than may pass, so that some still wait behind the last write
    for (int k = 0; k < most + 60; k += 2) void'(reads.add(1'b0, 2 + k / 2 % 8, row + addr_t'(16 * (k % 128)) + 8, 2));
    counts.delete(); reading = 1'b1;
    run_axi(reads);
    wait_served();
    clk_rst.wait_cycles(4);
    reading = 1'b0;
    `uvm_info("COUNTS", $sformatf("MAX_PASS %0d, %0d writes to %0s: passed %p", most, wait_for, two_banks ? "two banks" : "one bank", counts), UVM_LOW)
    if (counts.size() != wait_for) `uvm_error("TARGETS", $sformatf("%0d of %0d writes had their command behind a read", counts.size(), wait_for))
    foreach (counts[n]) begin
      all &= counts[n] == most;
      if (counts[n] > most) `uvm_error("PASSED_TOO_OFTEN", $sformatf("a write was passed %0d times, and MAX_PASS is %0d", counts[n], most))
    end
    goals.hit(goal(two_banks, most == 255), all && counts.size() == wait_for);
  endtask
endclass
