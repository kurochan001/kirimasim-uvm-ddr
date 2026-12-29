// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The bursts on the AXI port in the cases that random traffic meets by luck alone (sections 2.3, 5.8 and 6.2). Each test brings
// the block into the case that its item names, and says with a goal that it has come.

// Bursts that go to the driver at once, without a wait for an older one. ddr_mc_list_seq keeps at most 16 open and waits for the oldest
// of them. Here the limit is that of the driver, cfg.axi.max_reads and max_writes.
class ddr_mc_offer_seq extends axi4_mgr_base_seq;
  axi4_mgr_item items[$];

  `uvm_object_utils(ddr_mc_offer_seq)

  function new(string name = "ddr_mc_offer_seq");
    super.new(name);
  endfunction

  function axi4_mgr_item add(bit write, int unsigned id, addr_t addr, int unsigned beats, int unsigned size = 3, bit [1:0] burst = INCR);
    axi4_mgr_item t = axi4_mgr_item::type_id::create("t");
    t.set(write, id, addr, beats, size, burst);
    if (write) t.choose_data();
    items.push_back(t);
    return t;
  endfunction

  // With `one` the others go out only while it has not ended. They wait for each other, and never for that one
  axi4_mgr_item one;
  int           sent;

  virtual task body();
    sent = 0;
    while (sent < items.size() && (one == null || !one.done)) begin
      if (one != null && sent >= 6 && items[sent-6] != one) items[sent-6].wait_end();
      send(items[sent++]);
    end
    for (int n = 0; n < sent; n++) items[n].wait_end();
  endtask
endclass

// A test that looks at the ports of each cycle. `ports` has the requests, the rows and the refresh of this cycle.
virtual class ddr_mc_watch_test extends ddr_mc_base_test;
  protected ddr_mc_follow ports;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ports = new;
  endfunction

  virtual task run_phase(uvm_phase phase);
    fork
      forever begin
        @(cfg.probe.cb);
        ports.step(cfg.probe.cb.now);
        if (cfg.probe.cb.now.rst_n === 1'b1) look(cfg.probe.cb.now);
      end
    join_none
    super.run_phase(phase);
  endtask

  virtual function void look(ddr_mc_ports_t p);
  endfunction

  // Lines that random bursts may use, each written in full. The DRAM gives X for a byte that nobody has written
  protected task fill_lines(addr_t starts[$], int bytes);
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    foreach (starts[n]) for (int at = 0; at < bytes; at += 2048) void'(fill.add(1'b1, n % 16, starts[n] + at, (bytes - at > 2048 ? 2048 : bytes - at) / 8));
    run_axi(fill);
    wait_served();
  endtask

  protected function addr_t random_row();
    return addr_t'($urandom) & ((addr_t'(32'h1000_0000) << (settings.map_rows < 0 ? 2 : settings.map_rows)) - 1) & ~addr_t'(32'h3fff);
  endfunction
endclass

// AXI-04: the order of the bursts with one ID. The first half of the bursts has two IDs, the second half goes through all sixteen, so
// that any eight in a row are different. A burst stays in the row of the one before it or takes another one.
class t_ids extends ddr_mc_watch_test;
  protected bit measuring;

  `uvm_component_utils(t_ids)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
  endfunction

  virtual task body();
    addr_t pages[$];
    goals.need("two reads of one ID were outstanding"); goals.need("two writes of one ID were outstanding");
    goals.need("8 reads of different IDs were outstanding"); goals.need("8 writes of different IDs were outstanding");
    start_dram();
    for (int n = 0; n < 12; n++) pages.push_back(random_row() | addr_t'(n % 4) << 12);
    fill_lines(pages, 256);
    measuring = 1'b1;
    for (int part = 0; part < 2; part++) begin
      ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
      bit             directions[$];
      int             few[2] = '{$urandom_range(15), 0}, next[2], page = 0;
      few[1] = (few[0] + $urandom_range(15, 1)) % 16;
      for (int n = 0; n < 200; n++) directions.push_back(1'(n % 2));
      directions.shuffle();
      foreach (directions[n]) begin
        int beats = $urandom_range(8, 1), id = part == 0 ? few[$urandom_range(1)] : next[directions[n]]++ % 16;
        if ($urandom_range(1)) page = $urandom_range(pages.size() - 1);
        void'(list.add(directions[n], id, pages[page] + addr_t'(8 * $urandom_range(32 - beats)), beats));
      end
      run_axi(list);
    end
  endtask

  virtual function void look(ddr_mc_ports_t p);
    if (!measuring) return;
    for (int d = 0; d < 2; d++) begin
      int different = 0;
      bit same = 1'b0;
      foreach (ports.ids[d][n]) begin different += int'(ports.ids[d][n] > 0); same |= ports.ids[d][n] >= 2; end
      goals.hit(d ? "two writes of one ID were outstanding" : "two reads of one ID were outstanding", same);
      goals.hit(d ? "8 writes of different IDs were outstanding" : "8 reads of different IDs were outstanding", different == 8);
    end
  endfunction
endclass

// AXI-06: write data that comes 0, 1, 10 and 100 cycles before its address, and addresses that come during the data of the burst before
class t_data_first extends ddr_mc_watch_test;
  protected int leads[4] = '{0, 1, 10, 100};
  protected int data_at, address_at;                   // of a single burst: the first cycles with WVALID and AWVALID, or -1
  protected bit measuring, in_data;                    // in_data: some of the beats of a burst have come, and not the last one
  protected int ended_at = -1;                         // the cycle of the last beat of a burst

  `uvm_component_utils(t_data_first)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
  endfunction

  protected function string lead_goal(int lead);
    return $sformatf("data waited for an address that came %0d cycles later", lead);
  endfunction

  virtual task body();
    ddr_mc_mirror   mirror = new;
    addr_t          page = random_row();
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    foreach (leads[n]) goals.need(lead_goal(leads[n]));
    goals.need("the data of two bursts followed without a gap"); goals.need("an address came during the data of the burst before");
    start_dram();
    void'(fill.add(1'b1, 0, page, 128));
    run_axi(fill);
    mirror.write_all(fill);
    repeat (8) begin
      ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes"), reads = ddr_mc_list_seq::type_id::create("reads");
      // One burst for each lead, and the next one after its end, so that its data does not wait behind that of another one
      leads.shuffle();
      foreach (leads[n]) begin
        ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
        axi4_mgr_item   w = one.add(1'b1, $urandom_range(15), page + addr_t'(8 * $urandom_range(120)), $urandom_range(8, 1));
        w.address_wait = leads[n];
        data_at = -1; address_at = -1; measuring = 1'b1;
        run_axi(one);
        measuring = 1'b0;
        if (address_at - data_at != leads[n]) `uvm_error("LEAD", $sformatf("the data came %0d cycles before the address, and not %0d", address_at - data_at, leads[n]))
        else goals.hit(lead_goal(leads[n]));
        mirror.write_all(one);
      end
      // The addresses go out as fast as the block takes them, and the data has no gap
      repeat (8) void'(writes.add(1'b1, $urandom_range(15), page + addr_t'(8 * $urandom_range(116)), $urandom_range(12, 1)));
      run_axi(writes);
      mirror.write_all(writes);
      void'(reads.add(1'b0, 0, page, 128));
      run_axi(reads);
      mirror.compare_all(reads);
    end
  endtask

  virtual function void look(ddr_mc_ports_t p);
    if (measuring && p.wvalid && data_at < 0) data_at = ports.cycle;
    if (measuring && p.awvalid && address_at < 0) address_at = ports.cycle;
    goals.hit("an address came during the data of the burst before", p.awvalid && p.awready && in_data);
    if (p.wvalid && p.wready) begin
      goals.hit("the data of two bursts followed without a gap", !in_data && ended_at == ports.cycle - 1);
      in_data = !p.wlast;
      if (p.wlast) ended_at = ports.cycle;
    end
  endfunction
endclass

// AXI-07: a write is posted. Its response comes after its last beat and before its WRITE, also while a refresh is urgent, when the
// block may send no WRITE at all. POSTPONE is 0, so a refresh is urgent as soon as an interval ends.
class t_early_response extends ddr_mc_watch_test;
  localparam int ID = 9;

  protected place_t target;
  protected bit     tracking, closed, answered;
  protected int     answered_at = -1, met_closed, met_urgent;
  protected bit     urgent_then;                       // a refresh was due and had no REFRESH when the response came

  `uvm_component_utils(t_early_response)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
    settings.postpone = 0;
    settings.trefi = 500;
  endfunction

  virtual task body();
    goals.need("a response came before the WRITE of its burst, whose row was closed"); goals.need("a response came while a refresh was urgent, and the WRITE of its burst after it");
    start_dram();
    repeat (10) begin
      ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
      add_target(one);
      run_axi(one);
      wait_served();
    end
    // The rows that eight writes have just used take some time to close. The target follows them, and its last beat comes a few cycles
    // after the end of the interval
    for (int round = 0; round < 40 && met_urgent < 5; round++) begin
      ddr_mc_list_seq many = ddr_mc_list_seq::type_id::create("many");
      int             early = 16 + round % 6;
      for (int n = 0; n < 8; n++) void'(many.add(1'b1, n, random_row() | addr_t'(n % 4) << 12, 2));
      add_target(many);
      while (ports.to_tick() != early) clk_rst.wait_cycles(1);
      run_axi(many);
      wait_served();
    end
    goals.hit("a response came before the WRITE of its burst, whose row was closed", met_closed > 0);
    goals.hit("a response came while a refresh was urgent, and the WRITE of its burst after it", met_urgent > 0);
    `uvm_info("POSTED", $sformatf("%0d responses before the WRITE to a closed row, %0d while a refresh was urgent", met_closed, met_urgent), UVM_LOW)
  endtask

  // One line of a random row
  protected function void add_target(ddr_mc_list_seq list);
    addr_t line = random_row() | addr_t'($urandom_range(1023)) << 4;
    void'(list.add(1'b1, ID, line, $urandom_range(2, 1)));
    target = place_of(2'(settings.map_mode), line);
    tracking = 1'b1; answered = 1'b0; urgent_then = 1'b0; closed = 1'b0;
  endfunction

  virtual function void look(ddr_mc_ports_t p);
    if (!tracking) return;
    if (p.awvalid && p.awready && p.awid == ID) closed = !ports.is_open(target);
    if (p.bvalid && p.bid == ID && !answered) begin
      int at = ports.find(1'b1, target, 1'b1);
      answered = 1'b1; answered_at = ports.cycle;
      // Section 2.3: not before the handshake of the last beat. Then the request waits, or it has had its WRITE
      if (at < 0 && ports.find(1'b1, target) >= 0) `uvm_error("RESPONSE_EARLY", $sformatf("BVALID comes in cycle %0d, before the last beat of the burst", ports.cycle))
      if (at >= 0 && closed) met_closed++;
      urgent_then = at >= 0 && ports.owed() > 0;
    end
    // The block retires a refresh up to 3 cycles before its REFRESH. It was still urgent when the REFRESH comes later than that
    foreach (ports.commands[n]) if (ports.commands[n].kind == ddr_pkg::REFRESH) begin
      if (urgent_then && ports.cycle - answered_at > 3) met_urgent++;
      urgent_then = 1'b0;
    end
    foreach (ports.served[n]) if (ports.served[n].write && ports.served[n].request.place == target) tracking = 1'b0;
  endfunction
endclass

// AXI-08: twelve reads and twelve writes are offered at once, and the manager takes no answer at first. In two of the four rounds a
// third of the bursts are refused.
class t_eight_open extends ddr_mc_watch_test;
  protected bit waited[2];

  `uvm_component_utils(t_eight_open)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  protected function string both_goal(bit with_refused);
    return $sformatf("8 reads and 8 writes were outstanding at one time%0s", with_refused ? ", with refused bursts among them" : "");
  endfunction

  virtual task body();
    addr_t pages[$];
    goals.need(both_goal(1'b0)); goals.need(both_goal(1'b1)); goals.need("the ninth read was taken after another one had ended"); goals.need("the ninth write was taken after another one had ended");
    start_dram();
    repeat (12) pages.push_back(random_row() | addr_t'($urandom_range(15)) << 10);
    fill_lines(pages, 128);
    for (int round = 0; round < 4; round++) begin
      ddr_mc_offer_seq all = ddr_mc_offer_seq::type_id::create("all");
      bit              refused_ones = 1'(round % 2);
      for (int n = 0; n < 24; n++) begin
        bit [1:0] kind = refused_ones && n % 6 < 2 ? 2'($urandom_range(3, 1)) : 2'd0;
        addr_t    page = pages[$urandom_range(11)];
        void'(all.add(1'(n % 2), $urandom_range(15), kind == 1 ? page | addr_t'(32'h4000_0000) : page, $urandom_range(8, 1), kind == 2 ? 2 : 3, kind == 3 ? FIXED : INCR));
      end
      cfg.axi.r_stall = 100; cfg.axi.b_stall = 100;
      clk_rst.wait_cycles(2);
      fork run_axi(all); join_none
      repeat (longest_wait / 10) if (ports.outstanding[0] < 8 || ports.outstanding[1] < 8) clk_rst.wait_cycles(1);
      goals.hit(both_goal(refused_ones), ports.outstanding[0] == 8 && ports.outstanding[1] == 8);
      clk_rst.wait_cycles($urandom_range(80, 40));
      if ($urandom_range(1)) cfg.axi.r_stall = 0; else cfg.axi.b_stall = 0;
      clk_rst.wait_cycles(100);
      cfg.axi.r_stall = 0; cfg.axi.b_stall = 0;
      foreach (all.items[n]) all.items[n].wait_end();
      wait_served();
    end
  endtask

  // Section 2.3: ARREADY and AWREADY are 0 in each cycle with 8 bursts outstanding. The address that waits then goes on after one has ended.
  virtual function void look(ddr_mc_ports_t p);
    bit [1:0] valid = {p.awvalid, p.arvalid}, ready = {p.awready, p.arready};
    for (int d = 0; d < 2; d++) begin
      string name = d ? "write" : "read";
      if (ports.outstanding[d] >= 8 && ready[d]) `uvm_error("NINTH_BURST", $sformatf("cycle %0d: the block is ready for an address with %0d %0s bursts outstanding", ports.cycle, ports.outstanding[d], name))
      if (valid[d] && !ready[d] && ports.outstanding[d] == 8) waited[d] = 1'b1;
      if (valid[d] && ready[d]) begin
        goals.hit($sformatf("the ninth %0s was taken after another one had ended", name), waited[d]);
        waited[d] = 1'b0;
      end
    end
  endfunction
endclass

// AXI-10: the manager takes no read data for ten intervals of the refresh, then no responses, then neither. Reads and writes wait at the
// port all the time. The refresh goes on, and its account holds: the intervals that have ended are the REFRESH commands and STATUS.REF_DEBT.
class t_no_answers_taken extends ddr_mc_watch_test;
  localparam int INTERVALS = 10;

  protected ddr_mc_traffic_seq streams[2];
  protected int taken;                                 // bursts that have ended
  protected int buffer_full;                           // cycles without a READ, while a read waits and RREADY is 0
  protected int status_owed, status_at = -10;          // at the last read of STATUS
  protected bit status_followed;                       // by a REFRESH within 3 cycles

  `uvm_component_utils(t_no_answers_taken)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
    settings.postpone = $urandom_range(7);
    settings.trefi = $urandom_range(320, 260);
  endfunction

  protected function string stall_goal(int which);
    return {"refreshes came while the manager took no ", which == 0 ? "read data" : which == 1 ? "responses" : "answers"};
  endfunction

  virtual task body();
    goals.need("the read buffer had no room for the reads that waited");
    for (int which = 0; which < 3; which++) goals.need(stall_goal(which));
    goals.need("the work went on after each stall");
    start_dram();
    foreach (streams[d]) begin
      streams[d] = ddr_mc_traffic_seq::type_id::create($sformatf("stream_%0d", d));
      streams[d].count = 1_000_000; streams[d].longest = 16; streams[d].longs = 0; streams[d].reads = d ? 0 : 100;
      streams[d].spread(2, 1, 4);
    end
    fork
      run_axi(streams[0]);
      run_axi(streams[1]);
    join_none
    clk_rst.wait_cycles(2 * settings.trefi);
    account_holds();
    for (int which = 0; which < 3; which++) begin
      int from, ended = 0;
      cfg.axi.r_stall = which == 1 ? 0 : 100;
      cfg.axi.b_stall = which == 0 ? 0 : 100;
      from = ports.refreshes;
      for (int n = 0; n < INTERVALS; n++) begin
        clk_rst.wait_cycles(settings.trefi);
        if (n % 3 == 2) account_holds();
        // No beat has moved for a long time, but reads wait. So the block has found no room for their lines
        if (which != 1 && n == INTERVALS / 2) goals.hit("the read buffer had no room for the reads that waited", ports.queue[0].size() > 0 && buffer_full > settings.trefi);
      end
      // POSTPONE and the refresh that is under way may keep some of them back, but not more than 8
      goals.hit(stall_goal(which), ports.refreshes - from >= INTERVALS - 8 && ports.refreshes > from);
      `uvm_info("STALL", $sformatf("%0d REFRESH commands in %0d intervals of stall %0d", ports.refreshes - from, INTERVALS, which), UVM_LOW)
      account_holds();
      cfg.axi.r_stall = 0; cfg.axi.b_stall = 0;
      ended = taken;
      clk_rst.wait_cycles(3 * settings.trefi);
      goals.hit("the work went on after each stall", which == 2 && taken > ended + 20);
      if (taken <= ended + 20) `uvm_error("STANDS_STILL", $sformatf("%0d bursts ended in three intervals after the stall %0d", taken - ended, which))
    end
    foreach (streams[d]) streams[d].stop_here();
    foreach (streams[d]) foreach (streams[d].sent[n]) streams[d].sent[n].wait_end();
    wait_served();
    account_holds();
  endtask

  // Section 5.8: STATUS shows the refreshes that are due and not retired. The block retires one in the cycle of its REFRESH, or up to 3
  // cycles before it. So the difference is 1 at the most, and only when a REFRESH follows within 3 cycles.
  protected task account_holds();
    bit        refused;
    bit [31:0] value;
    int        owed, debt;
    raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, 0);
    owed = status_owed; debt = int'(value[7:4]);
    clk_rst.wait_cycles(5);
    if (debt != owed && !(debt == owed - 1 && status_followed))
      `uvm_error("ACCOUNT", $sformatf("STATUS.REF_DEBT is %0d. %0d refreshes are due and have no REFRESH, and %0s REFRESH follows within 3 cycles", debt, owed, status_followed ? "a" : "no"))
  endtask

  virtual function void look(ddr_mc_ports_t p);
    if (p.psel && p.penable && p.pready && !p.pwrite && p.paddr == R_STATUS) begin
      status_owed = ports.owed(); status_at = ports.cycle; status_followed = 1'b0;
    end
    if (ports.cycle > status_at && ports.cycle <= status_at + 3) foreach (ports.commands[n]) if (ports.commands[n].kind == ddr_pkg::REFRESH) status_followed = 1'b1;
    if (p.rvalid && p.rready && p.rlast || p.bvalid && p.bready) taken++;
    if (ports.queue[0].size() == 0 || p.rready) buffer_full = 0; else buffer_full++;
    foreach (ports.served[n]) if (!ports.served[n].write) buffer_full = 0;
  endfunction
endclass

// Random traffic with more refused bursts than the settings of ddr_mc_traffic_seq give, for each of the four reasons
class ddr_mc_refused_seq extends ddr_mc_traffic_seq;
  int unsigned refused = 25;                           // percent of the bursts
  bit [1:0]    map_rows = 2'd2;

  `uvm_object_utils(ddr_mc_refused_seq)

  function new(string name = "ddr_mc_refused_seq");
    super.new(name);
  endfunction

  protected virtual function void choose(axi4_mgr_item t);
    super.choose(t);
    if (chance(refused)) refuse(t, $urandom_range(3));
  endfunction

  // 0: a size below 8 bytes, 1: FIXED, 2: WRAP, 3: an address outside the memory. The other parts stay as they are, as far as the protocol allows
  protected function void refuse(axi4_mgr_item t, int reason);
    addr_t       addr = t.at.addr;
    int unsigned beats = t.beats(), size = 3;
    bit [1:0]    burst = INCR;
    case (reason)
      0: size = $urandom_range(2);
      1: begin burst = FIXED; if (beats > 16) beats = 16; end
      2: begin burst = WRAP; beats = beats > 8 ? 16 : beats > 4 ? 8 : beats > 2 ? 4 : 2; addr &= ~addr_t'(7); end
      default: addr |= addr_t'($urandom_range(3 << (2 - map_rows) | (1 << (2 - map_rows)) - 1, 1)) << (28 + map_rows);
    endcase
    t.set(t.write, t.at.id, addr, beats, size, burst);
    if (t.write) t.choose_data(chance(with_holes) ? $urandom_range(100, 1) : 0);
  endfunction
endclass

// AXI-11: random traffic with random gaps. The environment counts how long each VALID of the manager waits, in this test and in every
// other one (ddr_mc_waits). The item wants a wait during an urgent refresh, so POSTPONE is small.
//
// Random traffic has bursts of both directions, and none of them waits for long behind sixteen others. So two more parts keep the
// block busy with one kind of bursts, for longer than the limit if need be, while one burst of another kind waits:
// - writes without a gap while a read waits for ARREADY, and reads while a write waits for AWREADY;
// - short reads, whose data the manager takes slowly, while one read waits for its turn to give data. This one is no VALID of the manager, so
//   the end of each burst has the same limit in this test.
class t_long_waits extends ddr_mc_goal_test;
  protected ddr_mc_follow ports;
  protected int waits_since = -1;                      // the first cycle in which a VALID waited and the refresh was urgent, -1 without one
  protected bit met;

  `uvm_component_utils(t_long_waits)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ports = new;
  endfunction

  virtual function void choose();
    super.choose();
    settings.postpone = $urandom_range(2);
    settings.trefi = $urandom_range(500, 200);
    bursts = 300;
  endfunction

  virtual task body();
    goals.need("a VALID of the manager waited while a refresh was urgent"); goals.need("one read waited among writes"); goals.need("one write waited among reads");
    goals.need("one read waited among short reads, and the manager took the data slowly");
    env.scoreboard.burst_deadline = env.waits.limit;
    super.body();
    busy_until_urgent();
    one_against_many();
  endtask

  // The gaps of the random traffic may leave a refresh early each time. Writes without a gap do not
  protected task busy_until_urgent();
    int from = ports.cycle;
    while (!met && ports.cycle < from + (settings.postpone + 4) * settings.trefi) begin
      ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes");
      for (int n = 0; n < 32; n++) void'(writes.add(1'b1, n % 16, addr_t'(n) << 12, 8));
      run_axi(writes);
    end
  endtask

  // `many` goes on until `one` has ended, or until its last burst
  protected task busy_while_waiting(ddr_mc_traffic_seq many, axi4_mgr_item one);
    ddr_mc_list_seq alone = ddr_mc_list_seq::type_id::create("alone");
    int             others = 0;
    alone.items.push_back(one);
    many.patches.push_back(32'h0010_0000); many.patches.push_back(32'h0020_1000); many.patch_bytes = 64;
    many.longs = 0; many.late_address = 0; many.late_data = 0; many.unaligned = 0;
    fork
      run_axi(many);
      begin
        while (!many.filled || many.sent.size() < 24) clk_rst.wait_cycles(1);          // the first eight have ended
        many.sent[15].wait_end();                      // so the stream is under way
        run_axi(alone);
        many.stop_here();
      end
    join
    foreach (many.sent[n]) many.sent[n].wait_end();
    wait_served();
    foreach (many.sent[n]) if (many.sent[n].valid_cycle > one.valid_cycle && many.sent[n].end_cycle < one.end_cycle) others++;
    `uvm_info("BUSY", $sformatf("%s: its address waited for %0d cycles, it ended after %0d, and %0d later bursts ended before it", one.convert2string(),
      one.address_cycle - one.valid_cycle, one.end_cycle - one.valid_cycle, others), UVM_LOW)
    // Bursts of the stream were open when the address came, and the stream went on behind it. A write has its response after a few cycles,
    // because the block holds its data, so those behind it need not come before its end
    begin
      int before_it = 0, behind_it = 0;
      foreach (many.sent[n]) begin
        if (many.sent[n].valid_cycle < one.valid_cycle && many.sent[n].end_cycle > one.valid_cycle) before_it++;
        if (many.sent[n].valid_cycle > one.valid_cycle) behind_it++;
      end
      goals.hit(one.write ? "one write waited among reads" : "one read waited among writes", one.completed() && before_it >= 2 && behind_it >= 1);
    end
  endtask

  protected task one_against_many();
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    void'(fill.add(1'b1, 0, 0, 2));
    run_axi(fill);
    cfg.axi.r_stall = 0; cfg.axi.b_stall = 0; cfg.axi.w_stall = 0; cfg.axi.max_reads = 8; cfg.axi.max_writes = 8;
    for (int d = 0; d < 2; d++) begin
      ddr_mc_traffic_seq many = ddr_mc_traffic_seq::type_id::create("many");
      axi4_mgr_item      one = axi4_mgr_item::type_id::create("one");
      many.reads = d ? 100 : 0; many.singles = 0; many.longest = 8; many.count = 1500;
      one.set(1'(d), 5, 0, 2);
      busy_while_waiting(many, one);
    end
    slow_manager();
  endtask

  // At most three reads are open, and the manager takes a beat only while all three are: one whose beat is offered, the one that waits,
  // and one that came after them. So the place of the last read that ended has a new one each time the block looks for the next. The
  // others are refused, so they need no DRAM.
  protected task slow_manager();
    ddr_mc_offer_seq reads = ddr_mc_offer_seq::type_id::create("reads");
    int              others = 0;
    for (int n = 0; n < 1500; n++) void'(reads.add(1'b0, n == 1 ? 1 : 0, n == 1 ? 0 : 32'h8000_0000, 1));
    reads.one = reads.items[1];
    cfg.axi.max_reads = 3; cfg.axi.r_stall = 100;
    fork : pulses
      forever begin
        @(cfg.probe.cb);
        #1ps;
        // One cycle of RREADY, and then a look at what it brought
        if (ports.outstanding[0] == 3 && cfg.probe.cb.now.rvalid) begin
          cfg.axi.r_stall = 0; @(cfg.probe.cb); #1ps;
          cfg.axi.r_stall = 100; @(cfg.probe.cb); #1ps;
        end
        if (reads.one.done || reads.sent == reads.items.size()) begin cfg.axi.r_stall = 0; break; end
      end
    join_none
    run_axi(reads);
    foreach (reads.items[n]) if (n > 1 && reads.items[n].done && reads.items[n].end_cycle < reads.one.end_cycle) others++;
    `uvm_info("TURN", $sformatf("the read that waits for its turn ended after %0d cycles, and %0d later ones before it", reads.one.end_cycle - reads.one.address_cycle, others), UVM_LOW)
    goals.hit("one read waited among short reads, and the manager took the data slowly", reads.one.completed() && others > 0);
  endtask

  virtual function void look(ddr_mc_ports_t p);
    bit waiting = 1'b0;
    ports.step(p);
    for (int n = 0; n < 3; n++) waiting |= env.waits.waits(n) > 0;
    if (waits_since < 0 && waiting && ports.owed() > ports.postpone) waits_since = ports.cycle;
    // The refresh was urgent for sure when its REFRESH comes more than 3 cycles later
    foreach (ports.commands[n]) if (ports.commands[n].kind == ddr_pkg::REFRESH) begin
      met |= waits_since >= 0 && ports.cycle - waits_since > 3;
      goals.hit("a VALID of the manager waited while a refresh was urgent", met);
      waits_since = -1;
    end
  endfunction
endclass

// BAD-02: one burst of four is refused, and there are three IDs. So refused and served bursts of one ID wait for each other all the time
class t_refused_between extends ddr_mc_goal_test;
  protected bit    flags[2][16][$];                    // by direction and ID: the outstanding bursts in their order, 1 for a refused one

  `uvm_component_utils(t_refused_between)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    refused_part = 0;                                  // those of the sequence alone
    ddr_mc_traffic_seq::type_id::set_type_override(ddr_mc_refused_seq::get_type());
  endfunction

  protected function string side_goal(int d, bit refused_first);
    return $sformatf("a %0s burst was taken while a %0s one of its ID was outstanding, %0s", refused_first ? "served" : "refused", refused_first ? "refused" : "served", d ? "writes" : "reads");
  endfunction

  virtual task body();
    for (int d = 0; d < 2; d++) for (int k = 0; k < 2; k++) goals.need(side_goal(d, 1'(k)));
    super.body();
    goals.hit("a burst was refused", env.scoreboard.refused_bursts > 0);
  endtask

  protected virtual function void shape(ddr_mc_traffic_seq traffic);
    ddr_mc_refused_seq mixed;
    if (!$cast(mixed, traffic)) `uvm_fatal("OVERRIDE", "the traffic is no ddr_mc_refused_seq")
    mixed.map_rows = 2'(settings.map_rows);
    mixed.ids = 16'h0007 << $urandom_range(13);
    mixed.reads = 50;
  endfunction

  virtual function void look(ddr_mc_ports_t p);
    if (p.arvalid && p.arready) take(0, p.arid, p.arsize != 3 || p.arburst != INCR || !inside_memory(2'(settings.map_rows), p.araddr));
    if (p.awvalid && p.awready) take(1, p.awid, p.awsize != 3 || p.awburst != INCR || !inside_memory(2'(settings.map_rows), p.awaddr));
    if (p.rvalid && p.rready && p.rlast) void'(flags[0][p.rid].pop_front());
    if (p.bvalid && p.bready) void'(flags[1][p.bid].pop_front());
  endfunction

  protected function void take(int d, bit [3:0] id, bit refused);
    foreach (flags[d][id][n]) if (flags[d][id][n] != refused) goals.hit(side_goal(d, flags[d][id][n]));
    flags[d][id].push_back(refused);
  endfunction
endclass
