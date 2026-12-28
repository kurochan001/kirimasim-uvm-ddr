// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The AXI4 manager agent without a design. A small subordinate in this module answers it and writes down what it saw. The
// test compares three records of each burst: what the sequence asked and got, what the subordinate saw and sent, and what the
// monitor reports. It walks through a burst byte by byte, and so does not share the arithmetic of axi4_pkg.
// "PART" lines say which labels and message IDs must be reported until the next one.
module tb;
  import uvm_pkg::*;
  import axi4_pkg::*;
  import axi4_mem_agent_pkg::*;
  import axi4_mgr_agent_pkg::*;
  `include "uvm_macros.svh"

  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  axi4_if vif (.clk, .rst_n);
  int checks = 0;

  // The subordinate ----------------------------------------------------------------------------------

  class got_t;
    bit write;
    burst_t at;
    bit [3:0] cache;
    bit [2:0] prot;
    bit [63:0] data[$];
    bit [7:0] strb[$];
    bit [1:0] resp[$];
    int unsigned valid, address, first, last, done, due;
    int beat;
  endclass
  typedef struct packed { bit [63:0] data; bit [7:0] strb; bit [31:0] cycle; } beat_t;
  got_t  all_reads[$], all_writes[$];                    // in the order of their addresses
  got_t  r_open[$], w_wait[$], b_open[$], r_now, b_now;
  beat_t early[$];
  int    stall_a = 0, stall_w = 0, delay = 0;            // percent of the cycles without READY; most cycles before an answer
  bit    mix = 1'b0;                                     // answers of other IDs out of order, read beats mixed
  bit    mute = 1'b0;                                    // no answers
  int    last_fault = 0;                                 // RLAST: 1 comes a beat early, 2 does not come
  int unsigned ar_since, aw_since;
  bit    ar_offered = 1'b0, aw_offered = 1'b0;
  // What the test looks at
  int    cycles = 0, low_r = 0, low_b = 0, w_idle = 0, early_r = 0, early_b = 0, reads_now = 0, writes_now = 0, most_reads = 0, most_writes = 0;
  logic  was_rvalid = 1'b0, was_bvalid = 1'b0;

  function automatic bit go(int stall);
    return stall == 0 || $urandom_range(99) >= stall;
  endfunction

  // The first burst of an ID, or any other one when answers may change their order
  function automatic got_t pick(ref got_t from[$], input int unsigned now, input got_t current);
    got_t ready[$];
    bit   seen[bit [3:0]];
    if (current != null && !mix) return current;
    foreach (from[n]) begin
      if (seen.exists(from[n].at.id)) continue;
      seen[from[n].at.id] = 1'b1;
      if (from[n].due <= now) ready.push_back(from[n]);
      if (!mix) break;
    end
    if (ready.size() == 0) return current;
    return ready[$urandom_range(ready.size() - 1)];
  endfunction

  function automatic void remove(ref got_t from[$], input got_t x);
    foreach (from[n]) if (from[n] == x) begin from.delete(n); return; end
  endfunction

  always @(posedge clk) begin
    automatic got_t x;
    if (!rst_n) begin
      r_open.delete(); w_wait.delete(); b_open.delete(); early.delete(); r_now = null; b_now = null;
      ar_offered = 1'b0; aw_offered = 1'b0; reads_now = 0; writes_now = 0;
      vif.rvalid <= 1'b0; vif.bvalid <= 1'b0; vif.arready <= 1'b0; vif.awready <= 1'b0; vif.wready <= 1'b0;
      vif.rid <= '0; vif.rdata <= '0; vif.rresp <= '0; vif.rlast <= 1'b0; vif.bid <= '0; vif.bresp <= '0;
    end else begin
      cycles++;
      low_r += int'(!vif.rready); low_b += int'(!vif.bready); w_idle += int'(!vif.wvalid);
      early_r += int'(vif.rready && !was_rvalid); early_b += int'(vif.bready && !was_bvalid);
      was_rvalid = vif.rvalid; was_bvalid = vif.bvalid;
      // Answers that were taken
      if (vif.bvalid && vif.bready && b_now != null) begin b_now.done = vif.cycle; remove(b_open, b_now); b_now = null; writes_now--; end
      if (vif.rvalid && vif.rready && r_now != null) begin
        if (r_now.beat == 0) r_now.first = vif.cycle;
        r_now.last = vif.cycle; r_now.beat++;
        if (r_now.beat > int'(r_now.at.len)) begin r_now.done = vif.cycle; remove(r_open, r_now); r_now = null; reads_now--; end
      end
      // Requests
      if (vif.arvalid) begin
        if (!ar_offered) begin ar_since = vif.cycle; reads_now++; end
        ar_offered = !vif.arready;
        if (vif.arready) begin
          x = new; x.at = '{vif.arid, vif.araddr, vif.arlen, vif.arsize, vif.arburst}; x.cache = vif.arcache; x.prot = vif.arprot;
          x.valid = ar_since; x.address = vif.cycle; x.due = vif.cycle + $urandom_range(delay);
          repeat (int'(x.at.len) + 1) begin x.data.push_back({$urandom, $urandom}); x.resp.push_back($urandom_range(3) != 0 ? 2'd0 : 2'($urandom)); end
          all_reads.push_back(x); r_open.push_back(x);
        end
      end
      if (vif.awvalid) begin
        if (!aw_offered) begin aw_since = vif.cycle; writes_now++; end
        aw_offered = !vif.awready;
        if (vif.awready) begin
          x = new; x.write = 1'b1; x.at = '{vif.awid, vif.awaddr, vif.awlen, vif.awsize, vif.awburst}; x.cache = vif.awcache; x.prot = vif.awprot;
          x.valid = aw_since; x.address = vif.cycle; x.resp.push_back(2'($urandom));
          all_writes.push_back(x); w_wait.push_back(x);
        end
      end
      if (vif.wvalid && vif.wready) early.push_back('{vif.wdata, vif.wstrb, vif.cycle});
      while (w_wait.size() > 0 && early.size() > 0) begin
        automatic beat_t b = early.pop_front();
        x = w_wait[0];
        if (x.data.size() == 0) x.first = b.cycle;
        x.last = b.cycle; x.data.push_back(b.data); x.strb.push_back(b.strb);
        if (x.data.size() > int'(x.at.len)) begin x.due = vif.cycle + $urandom_range(delay); b_open.push_back(w_wait.pop_front()); end
      end
      if (reads_now > most_reads) most_reads = reads_now;
      if (writes_now > most_writes) most_writes = writes_now;
      // The next answers. One that is offered stays until it is taken.
      if (!(vif.bvalid && !vif.bready)) begin
        b_now = mute ? null : pick(b_open, vif.cycle, null);
        vif.bvalid <= b_now != null;
        if (b_now != null) begin vif.bid <= b_now.at.id; vif.bresp <= b_now.resp[0]; end
      end
      if (!(vif.rvalid && !vif.rready)) begin
        r_now = mute ? null : pick(r_open, vif.cycle, r_now);
        vif.rvalid <= r_now != null;
        if (r_now != null) begin
          vif.rid <= r_now.at.id; vif.rdata <= r_now.data[r_now.beat]; vif.rresp <= r_now.resp[r_now.beat];
          vif.rlast <= last_fault == 1 ? r_now.beat + 1 >= int'(r_now.at.len) : last_fault == 2 ? 1'b0 : r_now.beat == int'(r_now.at.len);
        end
      end
      vif.arready <= go(stall_a); vif.awready <= go(stall_a); vif.wready <= go(stall_w);
    end
  end

  // The test -------------------------------------------------------------------------------------------

  class t_axi4_mgr extends uvm_test;
    `uvm_component_utils(t_axi4_mgr)
    axi4_mgr_agent agent, watcher;
    axi4_mgr_cfg   cfg, watcher_cfg;
    uvm_tlm_analysis_fifo #(axi4_mem_item) requests, seen;
    axi4_mgr_item  sent[$];
    string         name;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      cfg = axi4_mgr_cfg::type_id::create("cfg");
      cfg.vif = vif;
      watcher_cfg = axi4_mgr_cfg::type_id::create("watcher_cfg");
      watcher_cfg.vif = vif; watcher_cfg.is_active = UVM_PASSIVE; watcher_cfg.coverage_on = 1'b0;
      uvm_config_db#(axi4_mgr_cfg)::set(this, "agent", "cfg", cfg);
      uvm_config_db#(axi4_mgr_cfg)::set(this, "watcher", "cfg", watcher_cfg);
      agent = axi4_mgr_agent::type_id::create("agent", this);
      watcher = axi4_mgr_agent::type_id::create("watcher", this);
      requests = new("requests", this); seen = new("seen", this);
    endfunction

    function void connect_phase(uvm_phase phase);
      agent.monitor.request_ap.connect(requests.analysis_export);
      watcher.monitor.ap.connect(seen.analysis_export);
    endfunction

    function void same(string what, longint got, longint expected);
      checks++;
      if (got !== expected) `uvm_error("CHECK", $sformatf("%s: %s: got %0h, expected %0h", name, what, got, expected))
    endfunction

    function void in_range(string what, longint got, longint low, longint high);
      checks++;
      if (got < low || got > high) `uvm_error("CHECK", $sformatf("%s: %s: got %0d, expected %0d to %0d", name, what, got, low, high))
    endfunction

    // The lanes that a beat covers, from a walk through the burst byte by byte
    function bit [7:0] walk(burst_t at, int beat);
      bit [31:0] size = 32'd1 << at.size, total = size * (32'(at.len) + 1), position = at.addr, bottom = at.addr / total * total;
      for (int n = 0; n <= beat; n++) begin
        if (at.burst == 2'd0) position = at.addr;
        walk = 8'h0;
        do begin walk[position % 8] = 1'b1; position++; end while (position % size != 0);
        if (at.burst == 2'd2 && position == bottom + total) position = bottom;
      end
    endfunction

    // Is the burst legal? Its bytes one after the other: the lanes that a strobe may use, the page and the shape
    function void legal(got_t x);
      bit [31:0] size = 32'd1 << x.at.size, total = size * (32'(x.at.len) + 1), position = x.at.addr, bottom = x.at.addr / total * total;
      bit [7:0]  lanes;
      bit        one_page = 1'b1;
      same("type", x.at.burst inside {2'd0, 2'd1, 2'd2}, 1);
      if (x.at.burst == 2'd0) in_range("beats of a FIXED burst", x.at.len + 1, 1, 16);
      if (x.at.burst == 2'd2) begin same("beats of a WRAP burst", x.at.len + 1 inside {2, 4, 8, 16}, 1); same("a WRAP burst starts at a whole beat", x.at.addr % size, 0); end
      for (int n = 0; n <= int'(x.at.len); n++) begin
        if (x.at.burst == 2'd0) position = x.at.addr;
        lanes = 8'h0;
        do begin lanes[position % 8] = 1'b1; if (position / 4096 != x.at.addr / 4096) one_page = 1'b0; position++; end while (position % size != 0);
        if (x.at.burst == 2'd2 && position == bottom + total) position = bottom;
        if (x.write) same("strobes outside the beat", x.strb[n] & ~lanes, 0);
      end
      same("inside one page", one_page, 1);
    endfunction

    function void compare_burst(got_t x, axi4_mgr_item t, axi4_mem_item u);
      same("ID, address and shape", x.at, t.at); same("cache and protection", {x.cache, x.prot}, {t.cache, t.prot});
      same("ended with an answer", t.completed(), 1);
      same("beats", t.data.size(), x.data.size()); same("responses", t.resp.size(), x.resp.size());
      foreach (x.data[n]) same("data", t.data[n], x.data[n]);
      foreach (x.strb[n]) same("strobes", x.strb[n], t.strb[n]);
      foreach (x.resp[n]) same("response", t.resp[n], x.resp[n]);
      same("cycle of VALID", t.valid_cycle, x.valid); same("cycle of the address", t.address_cycle, x.address);
      same("cycle of the first beat", t.first_cycle, x.first); same("cycle of the last beat", t.last_cycle, x.last); same("cycle of the end", t.end_cycle, x.done);
      same("the monitor: burst", {u.write, u.at}, {x.write, x.at}); same("the monitor: end", u.end_cycle, x.done); same("the monitor: beats", u.data.size(), x.data.size());
      foreach (x.data[n]) same("the monitor: data", u.data[n], x.data[n]);
    endfunction

    // Everything since the last call, once it has ended
    function int later(int a, int b);
      return a > b ? a : b;
    endfunction

    task compare(bit check_legal = 1'b1);
      axi4_mem_item u, reads[$], writes[$];
      axi4_mgr_item r[$], w[$];
      foreach (sent[n]) begin sent[n].wait_end(); if (sent[n].write) w.push_back(sent[n]); else r.push_back(sent[n]); end
      repeat (2) @(posedge clk);
      while (requests.try_get(u)) if (u.write) writes.push_back(u); else reads.push_back(u);
      same("reads at the subordinate", all_reads.size(), r.size()); same("writes at the subordinate", all_writes.size(), w.size());
      same("reads at the monitor", reads.size(), r.size()); same("writes at the monitor", writes.size(), w.size());
      same("bursts at the passive agent", seen.used(), sent.size());
      seen.flush();
      if (all_reads.size() == r.size() && reads.size() == r.size()) foreach (r[n]) begin compare_burst(all_reads[n], r[n], reads[n]); if (check_legal) legal(all_reads[n]); end
      if (all_writes.size() == w.size() && writes.size() == w.size()) foreach (w[n]) begin compare_burst(all_writes[n], w[n], writes[n]); if (check_legal) legal(all_writes[n]); end
      forget();
    endtask

    function void forget();
      sent.delete(); all_reads.delete(); all_writes.delete(); requests.flush(); seen.flush();
    endfunction

    task start_part(string name, string labels = "");
      this.name = name;
      repeat (3) @(posedge clk);
      @(negedge clk) $display("PART %s: %s", name, labels);
      @(posedge clk);
      cycles = 0; low_r = 0; low_b = 0; w_idle = 0; early_r = 0; early_b = 0; most_reads = 0; most_writes = 0;
    endtask

    function axi4_mgr_item burst(bit write, int id, bit [31:0] addr, int beats, int size = 3, bit [1:0] kind = INCR);
      burst = axi4_mgr_item::type_id::create("t");
      burst.set(write, id, addr, beats, size, kind);
      if (write) burst.choose_data();
    endfunction

    task send(axi4_mgr_item t);
      axi4_mgr_burst_seq one = axi4_mgr_burst_seq::type_id::create("one");
      one.t = t; sent.push_back(t);
      fork one.start(agent.sequencer); join_none
      #0;
    endtask

    task run_random(axi4_mgr_random_seq s);
      s.start(agent.sequencer);
      foreach (s.sent[n]) sent.push_back(s.sent[n]);
    endtask

    function void bus(int address_stall, int data_stall, int most_delay, bit mixed);
      stall_a = address_stall; stall_w = data_stall; delay = most_delay; mix = mixed;
    endfunction

    task reset(int edges = 2);
      rst_n <= 1'b0;
      repeat (edges) @(posedge clk);
      rst_n <= 1'b1;
      @(posedge clk);
    endtask

    task run_phase(uvm_phase phase);
      axi4_mgr_random_seq s = axi4_mgr_random_seq::type_id::create("s");
      axi4_mgr_item t, u;
      int kinds[string], limits[$] = '{1, 2, 3, 7, 16}, all_or_none[2] = '{0, 100}, wraps = 0, noted;
      bit in_time;
      string wanted[$] = '{"type 0", "type 1", "type 2", "size 0", "size 1", "size 2", "size 3", "one beat", "long", "unaligned", "to the end of the page", "overtaken"};
      phase.raise_objection(this);
      repeat (3) @(posedge clk);
      rst_n <= 1'b1;

      start_part("fast");                        // nobody waits: no cycle without data or an address
      for (int n = 0; n < 8; n++) begin send(burst(1'b1, n, 32'h1000 + 32'h100 * n, 16)); send(burst(1'b0, n, 32'h2000 + 32'h100 * n, 16)); end
      foreach (sent[n]) sent[n].wait_end();
      for (int n = 2; n < 16; n++) begin
        same("an address in each cycle", sent[n].address_cycle, sent[n - 2].address_cycle + 1);
        same(sent[n].write ? "write data in each cycle" : "read data in each cycle", sent[n].last_cycle, sent[n - 2].last_cycle + 16);
      end
      same("the first data with its address", sent[0].first_cycle, sent[0].address_cycle);
      same("cycles with RREADY or BREADY at 0", low_r + low_b, 0);
      compare();
      send(burst(1'b1, 3, 32'h3000, 256)); send(burst(1'b0, 3, 32'h3800, 256));
      foreach (sent[n]) begin sent[n].wait_end(); same("256 beats without a gap", sent[n].last_cycle - sent[n].first_cycle, 255); end
      compare();

      start_part("shapes");                      // every legal shape, with everybody waiting now and then
      bus(30, 30, 20, 1'b1);
      cfg.w_stall = 30; cfg.r_stall = 30; cfg.b_stall = 30;
      s.count = 250; s.first_addr = 32'h0001_0000; s.last_addr = 32'h0004_ffff; s.narrow = 30; s.fixed = 15; s.wrap = 15; s.unaligned = 40; s.longs = 5;
      run_random(s);
      foreach (sent[n]) begin
        kinds[$sformatf("type %0d", sent[n].at.burst)]++; kinds[$sformatf("size %0d", sent[n].at.size)]++;
        if (sent[n].beats() == 1) kinds["one beat"]++;
        if (sent[n].beats() > 16) kinds["long"]++;
        if ((sent[n].at.addr & ((32'd1 << sent[n].at.size) - 1)) != 0) kinds["unaligned"]++;
        if (sent[n].at.addr[11:0] + (32'(sent[n].beats()) << sent[n].at.size) >= 4096) kinds["to the end of the page"]++;
        in_range("address", sent[n].at.addr, s.first_addr, s.last_addr);
      end
      foreach (sent[n]) if (n > 0 && sent[n].end_cycle < sent[n - 1].end_cycle) kinds["overtaken"]++;
      foreach (wanted[n]) in_range({"bursts of the kind: ", wanted[n]}, kinds.exists(wanted[n]) ? kinds[wanted[n]] : 0, 1, 249);
      compare();

      start_part("strobes of an item");           // without a bus: each shape and each first lane
      for (int kind = 0; kind < 3; kind++) for (int size = 0; size < 4; size++) for (int offset = 0; offset < 8; offset++) begin
        int count = kind == 2 ? 4 : 3, ones = 0;
        if (kind == 2 && offset % (1 << size) != 0) continue;
        t = burst(1'b1, 0, 32'h1000 + offset, count, size, 2'(kind));
        foreach (t.strb[n]) same($sformatf("strobes of a burst of the type %0d, size %0d, from the lane %0d, beat %0d", kind, size, offset, n), t.strb[n], walk(t.at, n));
        t.choose_data(100);
        foreach (t.strb[n]) same("only holes", t.strb[n], 0);
        t.choose_data(50);
        foreach (t.strb[n]) same("a strobe outside the beat", t.strb[n] & ~walk(t.at, n), 0);
      end
      t = burst(1'b1, 0, 32'h1000, 256); t.choose_data(50);
      kinds.delete(); foreach (t.strb[n]) kinds["ones"] += $countones(t.strb[n]);
      in_range("strobes that are left with 50 percent of holes", kinds["ones"], 900, 1150);
      for (int place = 0; place < 5; place++) for (int code = 0; code < 4; code++) begin
        t = burst(1'b0, 0, 32'h1000, 5); t.resp = new[5]; t.resp[place] = 2'(code);
        same($sformatf("the worst response, %0d in the place %0d", code, place), t.worst(), code);
        t.resp[4 - place] = DECERR; same("DECERR is worse than SLVERR", t.worst(), DECERR);
      end
      t = burst(1'b1, 4, 32'h5000, 4); t.strb = '{8'ha5, 8'h00, 8'h18, 8'h81}; send(t); t.wait_end();
      foreach (t.strb[n]) same("the strobes that the bus had", all_writes[0].strb[n], n == 0 ? 8'ha5 : n == 1 ? 8'h00 : n == 2 ? 8'h18 : 8'h81);
      compare();

      start_part("limits of the sequence");       // the smallest settings, and all waits late
      bus(0, 0, 0, 1'b0);
      cfg.w_stall = 0; cfg.r_stall = 0; cfg.b_stall = 0;
      foreach (limits[n]) for (int wait_most = 0; wait_most < 3; wait_most++) for (int kind = 0; kind < 3; kind++) begin
        s = axi4_mgr_random_seq::type_id::create("s");
        s.count = 24; s.first_addr = 32'h2000; s.last_addr = 32'h2fff; s.longest = limits[n]; s.max_wait = wait_most; s.narrow = 50; s.singles = 0;
        s.late_address = 100; s.late_data = 100; s.fixed = kind == 1 ? 100 : 0; s.wrap = kind == 2 ? 100 : 0;
        run_random(s);
        foreach (sent[k]) begin
          in_range("beats", sent[k].beats(), 1, limits[n]);
          in_range("wait before an address", sent[k].address_wait, wait_most != 0, wait_most); in_range("wait before data", sent[k].data_wait, wait_most != 0, wait_most);
          if (kind == 2 && sent[k].at.burst == WRAP) wraps++;
        end
        if (kind == 2) same("some bursts of the type WRAP", wraps != 0, limits[n] > 1);
        wraps = 0;
        compare();
      end

      start_part("holes of the sequence");
      foreach (all_or_none[n]) begin
        int holes = 0;
        s = axi4_mgr_random_seq::type_id::create("s");
        s.count = 64; s.first_addr = 32'h2000; s.last_addr = 32'h2fff; s.reads = 0; s.singles = 100; s.narrow = 0; s.unaligned = 0; s.fixed = 0; s.wrap = 0; s.with_holes = all_or_none[n];
        run_random(s);
        foreach (all_writes[k]) if (all_writes[k].strb[0] != 8'hff) holes++;
        same("writes on the bus", all_writes.size(), 64);
        if (all_or_none[n] == 0) same("writes with holes", holes, 0); else in_range("writes with holes", holes, 40, 64);
        compare();
      end

      start_part("settings of the sequence");
      cfg.w_stall = 0; cfg.r_stall = 0; cfg.b_stall = 0;
      s = axi4_mgr_random_seq::type_id::create("s");
      s.count = 120; s.first_addr = 32'h7003; s.last_addr = 32'h7204; s.ids = 16'h0204; s.longest = 5; s.reads = 25;
      run_random(s);
      kinds.delete();
      foreach (sent[n]) begin
        in_range("address", sent[n].at.addr, 32'h7003, 32'h7204); in_range("beats", sent[n].beats(), 1, 5);
        same("ID", sent[n].at.id inside {4'd2, 4'd9}, 1); same("whole beats", sent[n].at.size, 3); same("type", sent[n].at.burst, 1);
        kinds[sent[n].write ? "write" : "read"]++; kinds[$sformatf("%0d", sent[n].at.id)]++;
      end
      in_range("reads", kinds["read"], 12, 50); in_range("bursts with the ID 2", kinds["2"], 30, 90); in_range("bursts with the ID 9", kinds["9"], 30, 90);
      compare();
      s.count = 3; s.stop_waiting = 1'b1; s.reads = 100; delay = 200;
      run_random(s);
      same("the sequence did not wait", sent[2].done, 0);
      compare();

      start_part("bursts at a time");
      bus(0, 0, 40, 1'b0); delay = 40; cfg.max_reads = 3; cfg.max_writes = 5;
      s = axi4_mgr_random_seq::type_id::create("s");
      s.count = 100; s.longest = 2; s.late_address = 0; s.late_data = 0; s.last_addr = 32'hffff;
      run_random(s);
      same("reads at a time", most_reads, 3); same("writes at a time", most_writes, 5);
      compare();
      cfg.max_reads = 1; cfg.max_writes = 1; delay = 5;
      start_part("one at a time");
      s.count = 30; run_random(s);
      same("reads at a time", most_reads, 1); same("writes at a time", most_writes, 1);
      compare();
      cfg.max_reads = 16; cfg.max_writes = 16;

      start_part("stalls");                      // each channel has its own
      bus(0, 0, 0, 1'b0);
      cfg.w_stall = 20; cfg.r_stall = 45; cfg.b_stall = 70;
      for (int n = 0; n < 8; n++) send(burst(1'b1, 0, 32'h1000 * n, 256));
      foreach (sent[n]) sent[n].wait_end();
      in_range("percent of the cycles without write data", 100 * w_idle / cycles, 15, 25);
      in_range("percent of RREADY at 0", 100 * low_r / cycles, 40, 50);
      in_range("percent of BREADY at 0", 100 * low_b / cycles, 65, 75);
      compare();
      cfg.w_stall = 0; cfg.r_stall = 0; cfg.b_stall = 0;

      start_part("address and data");
      send(burst(1'b0, 1, 32'h1000, 1)); sent[0].wait_end();
      t = burst(1'b0, 1, 32'h2000, 1); t.address_wait = 0;
      u = burst(1'b0, 1, 32'h2000, 1); u.address_wait = 7;
      send(t); send(u); u.wait_end();
      same("the wait before an address", u.valid_cycle, t.address_cycle + 8);
      t = burst(1'b1, 1, 32'h3000, 4); t.address_wait = 10; send(t); t.wait_end();
      same("the data goes first", t.address_cycle - t.first_cycle, 10);
      t = burst(1'b1, 1, 32'h3000, 4); t.data_wait = 10; send(t); t.wait_end();
      same("the address goes first", t.first_cycle - t.address_cycle, 10); same("the wait is before the first beat alone", t.last_cycle - t.first_cycle, 3);
      compare();
      s = axi4_mgr_random_seq::type_id::create("s");
      s.count = 60; s.reads = 0; s.longest = 2; s.late_address = 60; s.late_data = 0;
      run_random(s);
      kinds.delete();
      foreach (sent[n]) kinds[sent[n].first_cycle < sent[n].address_cycle ? "data first" : "address first"]++;
      in_range("writes whose data goes first", kinds["data first"], 10, 60);
      compare();

      start_part("ready after valid");
      cfg.ready_after_valid = 1'b1;
      repeat (3) @(posedge clk);
      early_r = 0; early_b = 0;
      for (int n = 0; n < 10; n++) send(burst(n[0], n, 32'h4000, 3));
      foreach (sent[n]) sent[n].wait_end();
      same("RREADY before RVALID", early_r, 0); same("BREADY before BVALID", early_b, 0);
      compare();
      cfg.ready_after_valid = 1'b0;

      start_part("reset");                       // in the middle of bursts, at different times
      for (int round = 0; round < 12; round++) begin
        bus(40, 40, 10, 1'b1);
        for (int n = 0; n < 10; n++) send(burst(n[0], n % 3, 32'h1000 * n, 5));
        if (round % 4 == 3) repeat (8) send(burst(1'b0, 0, 32'h1000, 1));     // more than the driver takes at a time
        repeat (3 + 2 * round) @(posedge clk);
        reset(1 + round % 3);
        foreach (sent[n]) sent[n].wait_end();
        same("some bursts were ended by the reset", sent[0].done, 1);
        t = null;
        foreach (sent[n]) begin
          same("a way to end", sent[n].completed() ^ sent[n].was_reset, 1);
          if (sent[n].was_reset) t = sent[n];
          else same("a completed burst has its answers", sent[n].resp.size(), sent[n].write ? 1 : sent[n].beats());
        end
        same("a burst that the reset ended", t != null, 1);
        repeat (40) @(posedge clk);
        same("the monitor has nothing open", agent.monitor.open_bursts(), 0);
        forget();
        for (int n = 0; n < 4; n++) send(burst(n[0], 2, 32'h1000 * n, 3));
        compare();
      end
      bus(0, 0, 0, 1'b0);
      rst_n <= 1'b0;
      repeat (2) @(posedge clk);
      send(burst(1'b0, 5, 32'h1000, 2));         // one that comes during a reset waits for its end
      repeat (5) @(posedge clk);
      rst_n <= 1'b1;
      compare();

      start_part("stands still", "AXI4_MGR_STUCK");
      cfg.max_silence = 50; mute = 1'b1;
      send(burst(1'b0, 1, 32'h1000, 2)); send(burst(1'b1, 1, 32'h1000, 2));
      foreach (sent[n]) begin sent[n].wait_end(); same("given up", {sent[n].timed_out, sent[n].was_reset, sent[n].completed()}, 3'b100); end
      in_range("cycles until then", sent[1].end_cycle - sent[1].last_cycle, 50, 51);
      t = burst(1'b0, 1, 32'h1000, 2); send(t); #1 same("a later burst ends at once", {t.done, t.timed_out}, 2'b11);
      start_part("after it");                    // a reset brings the driver back
      reset(); mute = 1'b0; forget();
      for (int n = 0; n < 4; n++) send(burst(n[0], 2, 32'h1000 * n, 3));
      compare();
      delay = 45;                                // slow, but not still
      repeat (5) begin send(burst(1'b0, 1, 32'h1000, 1)); compare(); end
      delay = 0;

      for (int beats = 1; beats < 5; beats += 3) begin           // nothing is taken at first, or the write stops in its middle
        start_part($sformatf("taken after giving up, %0d beats", beats), "AXI4_MGR_STUCK");
        bus(beats == 1 ? 100 : 0, beats == 1 ? 100 : 0, 0, 1'b0); mute = 1'b1; cfg.max_silence = 10;
        repeat (3) @(posedge clk);
        send(burst(1'b1, 1, 32'h7000, beats)); send(burst(1'b0, 1, 32'h7100, 2));
        if (beats > 1) begin
          while (!(vif.wvalid && vif.wready)) @(posedge clk);
          stall_w = 100;
        end
        foreach (sent[n]) begin sent[n].wait_end(); same("given up", sent[n].timed_out, 1); end
        noted = beats == 1 ? 0 : all_writes[0].data.size();
        if (beats > 1) in_range("beats before the end", noted, 1, 3);
        else same("requests before the end", all_writes.size() + all_reads.size(), 0);
        bus(0, 0, 0, 1'b0);
        repeat (20) @(posedge clk);
        same("writes that were taken", all_writes.size(), 1); same("reads that were taken", all_reads.size(), 1);
        same("beats that were taken", all_writes[0].data.size() + early.size(), noted + 1);
        same("nothing is offered any more", {vif.arvalid, vif.awvalid, vif.wvalid}, 0);
        reset(); mute = 1'b0; forget();
        cfg.max_silence = 50;
        for (int n = 0; n < 4; n++) send(burst(n[0], 2, 32'h1000 * n, 3));
        compare();
      end

      // The time for a new address, for new data, for both or for the address of a read comes around the edge at which the driver
      // gives up
      for (int which = 0; which < 4; which++) for (int late = 7; late < 14; late++) begin
        start_part($sformatf("giving up with an offer due, case %0d, wait %0d", which, late), "AXI4_MGR_STUCK");
        bus(0, 0, 0, 1'b0); mute = 1'b1; cfg.max_silence = 10;
        t = burst(which < 3, 1, 32'h7000, 1); t.address_wait = which == 1 ? 0 : late; t.data_wait = which inside {0, 3} ? 0 : late;
        send(t); t.wait_end();
        same("given up", t.timed_out, 1);
        repeat (20) @(posedge clk);
        // The driver gives up 10 cycles after the last thing that moved: the burst itself, which leaves room for waits up to 8, or two
        // cycles later the channel of a write that did not wait. What is due before comes, and what is due after does not.
        in_time = 1'(late <= (which inside {0, 1} ? 10 : 8));
        same("addresses that were taken", all_reads.size() + all_writes.size(), 32'(which == 1 || in_time));
        same("beats that were taken", early.size() + (all_writes.size() > 0 ? all_writes[0].data.size() : 0), 32'(which == 0 || (which != 3 && in_time)));
        if (all_writes.size() > 0) in_range("the cycle of the address", all_writes[0].valid, 0, t.end_cycle);
        if (all_reads.size() > 0) in_range("the cycle of the address", all_reads[0].valid, 0, t.end_cycle);
        if (all_writes.size() > 0 && all_writes[0].data.size() > 0) in_range("the cycle of the data", all_writes[0].last, 0, t.end_cycle);
        foreach (early[n]) in_range("the cycle of the data", early[n].cycle, 0, t.end_cycle);
        same("nothing is offered any more", {vif.arvalid, vif.awvalid, vif.wvalid}, 0);
        noted = -1;                              // the last handshake, also one in the last cycle before the limit, begins the time again
        foreach (all_reads[n]) noted = later(noted, all_reads[n].address);
        foreach (all_writes[n]) begin noted = later(noted, all_writes[n].address); if (all_writes[n].data.size() > 0) noted = later(noted, all_writes[n].last); end
        foreach (early[n]) noted = later(noted, early[n].cycle);
        if (noted >= 0) same("cycles from the last handshake to the end", t.end_cycle - noted, 10);
        reset(); mute = 1'b0; forget();
      end
      start_part("an answer after the last offer in time");
      for (int write = 0; write < 2; write++) begin
        t = burst(1'(write), 1, 32'h7000, 1); t.address_wait = 8; t.data_wait = 8;
        send(t); t.wait_end();
        same("completed", t.completed(), 1);
        compare();
        repeat (5) @(posedge clk);
      end
      cfg.max_silence = 2000;

      start_part("room that a reset makes");      // a burst that waits for room comes after the reset, and once
      for (int edges = 1; edges < 4; edges++) for (int write = 0; write < 2; write++) begin
        cfg.max_reads = 1; cfg.max_writes = 1; mute = 1'b1;
        send(burst(1'(write), 1, 32'h5000, 2));
        repeat (5) @(posedge clk);
        send(burst(1'(write), 1, 32'h6000, 2));
        repeat (5) @(posedge clk);
        same("only the first burst is out", all_reads.size() + all_writes.size(), 1);
        reset(edges); mute = 1'b0;
        noted = vif.cycle;
        foreach (sent[n]) sent[n].wait_end();
        same("the first burst ends with the reset", {sent[0].was_reset, sent[0].completed()}, 2'b10);
        same("the second one is served", {sent[1].was_reset, sent[1].completed()}, 2'b01);
        in_range("its address comes after the reset", sent[1].valid_cycle, noted, noted + 5);
        repeat (10) @(posedge clk);
        same("addresses that were taken", all_reads.size() + all_writes.size(), 2);
        forget();
      end
      cfg.max_reads = 16; cfg.max_writes = 16;

      // Bursts that the protocol forbids go out as they are, and the interface reports them
      start_part("write over a page", "ap_aw_4k"); send(burst(1'b1, 0, 32'h1ff8, 2)); compare(1'b0);
      start_part("read over a page", "ap_ar_4k"); send(burst(1'b0, 0, 32'h1ff8, 2)); compare(1'b0);
      start_part("WRAP with 3 beats", "ap_ar_shape"); send(burst(1'b0, 0, 32'h1000, 3, 3, WRAP)); compare(1'b0);
      start_part("FIXED with 17 beats", "ap_aw_shape"); send(burst(1'b1, 0, 32'h1000, 17, 3, FIXED)); compare(1'b0);
      start_part("cache", "ap_aw_cache"); t = burst(1'b1, 0, 32'h1000, 1); t.cache = 4'h4; send(t); compare(1'b0);
      start_part("strobes outside the beat", "ap_w_lanes"); t = burst(1'b1, 0, 32'h1002, 1, 1); t.strb[0] = 8'h1c; send(t); compare(1'b0);

      // Faults of the subordinate, while the agent drives the bus
      start_part("response without a burst", "ap_b_wanted AXI4_STRAY");
      @(negedge clk) vif.bvalid = 1'b1; @(negedge clk) vif.bvalid = 1'b0;
      start_part("data without a burst", "ap_r_wanted AXI4_STRAY");
      @(negedge clk) vif.rvalid = 1'b1; @(negedge clk) vif.rvalid = 1'b0;
      start_part("RLAST too early", "ap_r_last ap_r_wanted"); last_fault = 1; send(burst(1'b0, 0, 32'h1000, 4)); compare(1'b0);
      start_part("RLAST missing", "ap_r_last"); last_fault = 2; send(burst(1'b0, 0, 32'h1000, 4)); compare(1'b0); last_fault = 0;
      start_part("response taken back", "ap_b_hold"); cfg.b_stall = 100; send(burst(1'b1, 0, 32'h1000, 1));
      do @(negedge clk); while (!vif.bvalid);
      @(negedge clk) vif.bvalid = 1'b0; @(negedge clk) vif.bvalid = 1'b1; cfg.b_stall = 0; compare(1'b0);
      start_part("unknown response", "ap_b_known AXI4_UNKNOWN"); send(burst(1'b1, 0, 32'h1000, 1));
      do @(negedge clk); while (!vif.bvalid);
      vif.bresp = 2'bx0; sent[0].wait_end(); repeat (2) @(posedge clk); forget();
      start_part("unknown VALID", "ap_valid_known"); @(negedge clk) vif.bvalid = 1'bx; @(negedge clk) vif.bvalid = 1'b0;
      start_part("end"); send(burst(1'b1, 0, 32'h1000, 1)); compare();

      in_range("percent of the coverage of the manager", $rtoi(agent.mgr_coverage.cg_manager.get_inst_coverage()), 100, 100);
      $display("CHECKS %0d", checks);
      start_part("a write without data", "AXI4_MGR_DATA");          // the last part: it ends the simulation
      t = axi4_mgr_item::type_id::create("t"); t.set(1'b1, 0, 32'h1000, 2);
      t.data = new[1]; t.strb = new[1];
      send(t);
      #100 phase.drop_objection(this);
    endtask
  endclass

  initial run_test();
endmodule
