// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The bursts, the place of their data and the order of requests (sections 2.3, 5.4 to 5.6).

// What the memory must hold, from the bursts and their answers alone. The scoreboard learns the order from the commands at the PHY
// interface. This one knows nothing of them, so it finds data that has changed places between two addresses, beats or IDs in a
// way of its own. A test uses it where the order of the bursts is certain: it reads after the last response of the writes.
class ddr_mc_mirror;
  protected bit [7:0] bytes[addr_t];
  int unsigned        compared, wrong;

  protected function addr_t beat_base(axi4_mgr_item t, int n);
    return (t.at.addr & ~addr_t'(7)) + addr_t'(8 * n);
  endfunction

  function void write(axi4_mgr_item t);
    foreach (t.data[n]) for (int k = 0; k < 8; k++) if (t.strb[n][k]) bytes[beat_base(t, n) + k] = t.data[n][8*k +: 8];
  endfunction

  function void compare(axi4_mgr_item t);
    if (!t.completed() || t.data.size() != t.beats()) begin
      wrong++;
      `uvm_error("MIRROR", $sformatf("%s has no whole answer", t.convert2string()))
      return;
    end
    foreach (t.data[n]) begin
      strb_t lanes = beat_lanes(t.at, n);
      for (int k = 0; k < 8; k++) if (lanes[k] && bytes.exists(beat_base(t, n) + k)) begin
        compared++;
        if (t.data[n][8*k +: 8] === bytes[beat_base(t, n) + k]) continue;
        wrong++;
        `uvm_error("MIRROR", $sformatf("beat %0d of %s has %h in the lane %0d, and the last write there brought %h", n, t.convert2string(), t.data[n][8*k +: 8], k, bytes[beat_base(t, n) + k]))
        break;
      end
    end
  endfunction

  function void write_all(ddr_mc_list_seq list);
    foreach (list.items[n]) write(list.items[n]);
  endfunction

  function void compare_all(ddr_mc_list_seq list);
    foreach (list.items[n]) compare(list.items[n]);
  endfunction
endclass

// AXI-01: 100 lines at random addresses. 64 of them are blocks of 128 bytes, so that bursts of 16 beats can read them
class t_write_read extends ddr_mc_base_test;
  `uvm_component_utils(t_write_read)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
    settings.map_rows = $urandom_range(2);
  endfunction

  virtual task body();
    ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes"), reads = ddr_mc_list_seq::type_id::create("reads");
    ddr_mc_mirror   mirror = new;
    addr_t          size = addr_t'(32'h1000_0000) << settings.map_rows, blocks[8], lines[$];
    bit [7:0]       banks;
    bit [2:0]       halves;                            // the low half alone, the high half alone, both together
    goals.need("each bank was used"); goals.need("both halves of a line were written alone and together"); goals.need("every byte was compared");
    start_dram();
    foreach (blocks[b]) begin
      blocks[b] = addr_t'($urandom) & (size - 1) & ~addr_t'(32'h387f) | addr_t'(b) << 11 | addr_t'($urandom_range(15)) << 7;
      for (int k = 0; k < 8; k++) lines.push_back(blocks[b] + addr_t'(16 * k));
    end
    while (lines.size() < 100) lines.push_back(addr_t'($urandom) & (size - 1) & ~addr_t'(15));
    lines.shuffle();
    foreach (lines[n]) begin
      place_t place = place_of(2'(settings.map_mode), lines[n]);
      banks[{place.group, place.bank}] = 1'b1;
      if ($urandom_range(1)) begin void'(writes.add(1'b1, $urandom_range(15), lines[n], 2)); halves[2] = 1'b1; end
      else begin
        bit first = 1'($urandom_range(1));
        void'(writes.add(1'b1, $urandom_range(15), lines[n] + (first ? 8 : 0), 1));
        void'(writes.add(1'b1, $urandom_range(15), lines[n] + (first ? 0 : 8), 1));
        halves[1:0] = 2'b11;
      end
    end
    foreach (blocks[b]) void'(reads.add(1'b0, $urandom_range(15), blocks[b], 16));
    foreach (lines[n])
      if ($urandom_range(1)) void'(reads.add(1'b0, $urandom_range(15), lines[n], 2));
      else begin void'(reads.add(1'b0, $urandom_range(15), lines[n] + 8, 1)); void'(reads.add(1'b0, $urandom_range(15), lines[n], 1)); end
    reads.items.shuffle();
    run_axi(writes);
    mirror.write_all(writes);
    run_axi(reads);
    mirror.compare_all(reads);
    goals.hit("each bank was used", banks == 8'hff);
    goals.hit("both halves of a line were written alone and together", halves == 3'b111);
    goals.hit("every byte was compared", mirror.compared == 8 * 128 + 100 * 16);
  endtask
endclass

// Goals on completed bursts as the AXI monitor saw them, independent of the sequence that sent them.
virtual class ddr_mc_observe_axi_test extends ddr_mc_base_test;
  uvm_analysis_imp #(axi4_mem_item, ddr_mc_observe_axi_test) observed;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    observed = new("observed", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    env.axi.monitor.ap.connect(observed);
  endfunction

  pure virtual function void write(axi4_mem_item t);
endclass

// AXI-02: the two tests divide the ten lengths between them. Exclude the initial fill from the counts.
class t_lengths extends ddr_mc_observe_axi_test;
  protected int lengths[$] = '{1, 2, 3, 4, 16, 256};
  protected bit between, measuring;
  protected bit [31:0] seen[int];
  protected bit [1:0] page_end;

  `uvm_component_utils(t_lengths)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
  endfunction

  virtual task body();
    ddr_mc_mirror   mirror = new;
    addr_t          page = addr_t'($urandom) & addr_t'(32'h3fff_f000);
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    int required[$] = '{1, 2, 3, 4, 16, 256};
    bit complete = 1'b1;
    if (between) required = '{15, 17, 128, 255};
    goals.need("each listed length started at each byte in both directions"); goals.need("both directions reached the last byte of a page");
    start_dram();
    void'(fill.add(1'b1, 0, page, 256)); void'(fill.add(1'b1, 1, page + 2048, 256));
    run_axi(fill);
    mirror.write_all(fill);
    wait_served();
    measuring = 1'b1;
    lengths.shuffle();
    foreach (lengths[n]) begin
      ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes"), reads = ddr_mc_list_seq::type_id::create("reads");
      int             starts[16];
      foreach (starts[s]) starts[s] = s;
      starts.shuffle();
      foreach (starts[s]) begin
        // The first beat lies in the half of the line that has the start. `last` is the last such beat that keeps the burst in the page
        int beats = lengths[n], half = starts[s] / 8, last = 512 - beats, beat;
        if (last % 2 != half) last--;
        beat = starts[s] % 8 == 0 || $urandom_range(3) == 0 ? last : 2 * $urandom_range((last - half) / 2) + half;
        void'(writes.add(1'b1, $urandom_range(15), page + addr_t'(8 * beat + starts[s] % 8), beats));
        void'(reads.add(1'b0, $urandom_range(15), page + addr_t'(8 * beat + starts[s] % 8), beats));
      end
      reads.items.shuffle();
      run_axi(writes);
      mirror.write_all(writes);
      run_axi(reads);
      mirror.compare_all(reads);
    end
    wait_served();
    foreach (required[n]) if (!seen.exists(required[n]) || seen[required[n]] != '1) begin
      complete = 1'b0;
      `uvm_error("LENGTH", $sformatf("missing address handshakes for %0d beats, starts seen in writes and reads %h", required[n], seen[required[n]]))
    end
    goals.hit("each listed length started at each byte in both directions", complete);
    goals.hit("both directions reached the last byte of a page", page_end == '1);
  endtask

  virtual function void write(axi4_mem_item t);
    int length = t.beats();
    if (!measuring || t.worst() != OKAY || t.at.size != 3 || t.at.burst != INCR) return;
    if (!seen.exists(length)) seen[length] = '0;
    seen[length][{t.write, t.at.addr[3:0]}] = 1'b1;
    if (int'(t.at.addr[11:3]) + length == 512) page_end[t.write] = 1'b1;
  endfunction
endclass

// ... and the lengths next to those of a whole number of lines, and two of any length
class t_lengths_between extends t_lengths;
  `uvm_component_utils(t_lengths_between)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    between = 1'b1;
    lengths = '{15, 17, 128, 255, $urandom_range(14, 5), $urandom_range(60, 18)};
  endfunction
endclass

// AXI-03: every byte lane alone, every byte of a line kept alone, random strobes, and strobes that are all 0 in one beat, in a line
// and in a burst
class t_strobes extends ddr_mc_observe_axi_test;
  protected bit [15:0] alone, kept;
  protected bit unaligned;

  // The byte number also fixes the DQS edge (bit 1) and the data lane (bit 0). tb_ddr_phy checks the inverse at both edges.
  virtual function void write(axi4_mem_item t);
    if (!t.write || t.worst() != OKAY) return;
    if (t.beats() == 1 && t.at.addr[2:0] == 0 && $onehot(t.strb[0]))
      alone[8*t.at.addr[3] +: 8] |= t.strb[0];
    if (t.beats() == 2 && t.at.addr[3:0] == 0 && $onehot(~{t.strb[1], t.strb[0]}))
      kept |= ~{t.strb[1], t.strb[0]};
    if (t.beats() == 2 && t.at.addr[3:0] == 3 && t.strb[0] == 8'hf8 && t.strb[1] == 8'hff) unaligned = 1'b1;
  endfunction
  `uvm_component_utils(t_strobes)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    ddr_mc_mirror   mirror = new;
    addr_t          page = addr_t'($urandom) & addr_t'(32'h3fff_f000);
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill"), masked = ddr_mc_list_seq::type_id::create("masked");
    int             earlier;
    goals.need("each byte was written alone and kept alone on the two DQS edges");
    goals.need("the lines without a strobe had their WRITE commands"); goals.need("the bytes before an unaligned start were kept");
    start_dram();
    void'(fill.add(1'b1, 0, page, 128));
    run_axi(fill);
    mirror.write_all(fill);

    for (int round = 0; round < 3; round++) begin
      ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes"), reads = ddr_mc_list_seq::type_id::create("reads");
      axi4_mgr_item   t;
      // One byte lane of each half of a line
      for (int k = 0; k < 16; k++) begin
        t = writes.add(1'b1, k, page + addr_t'(16 * k + 8 * (k / 8)), 1);
        t.strb[0] = strb_t'(1) << (k % 8);
      end
      repeat (24) begin
        t = writes.add(1'b1, $urandom_range(15), page + addr_t'(8 * $urandom_range(100)), $urandom_range(12, 1));
        foreach (t.strb[n]) t.strb[n] = strb_t'($urandom);
      end
      // The example of section 2.3: the address 3 with the strobes F8 and FF
      t = writes.add(1'b1, 3, page + addr_t'(32'h400 - 32'h80 + 16 * round + 3), 2);
      writes.items.shuffle();
      for (int at = 0; at < 1024; at += 256) void'(reads.add(1'b0, at / 256, page + at, 32));
      run_axi(writes);
      mirror.write_all(writes);
      run_axi(reads);
      mirror.compare_all(reads);
    end

    // No strobe in one beat of a line, in one line, and in a whole burst of four lines. Then 16 lines that each keep one byte
    wait_served();
    earlier = env.scoreboard.commands[ddr_pkg::WRITE];
    begin
      axi4_mgr_item   t;
      ddr_mc_list_seq reads = ddr_mc_list_seq::type_id::create("reads");
      t = masked.add(1'b1, 1, page, 2);              t.strb[0] = '0;
      t = masked.add(1'b1, 2, page + 32, 4);         t.strb[2] = '0; t.strb[3] = '0;
      t = masked.add(1'b1, 3, page + 128, 8);        foreach (t.strb[n]) t.strb[n] = '0;
      for (int k = 0; k < 16; k++) begin t = masked.add(1'b1, k, page + addr_t'(256 + 16 * k), 2); t.strb[k / 8] = ~(strb_t'(1) << (k % 8)); end
      run_axi(masked);
      wait_served();
      goals.hit("the lines without a strobe had their WRITE commands", env.scoreboard.commands[ddr_pkg::WRITE] - earlier == 1 + 2 + 4 + 16);
      mirror.write_all(masked);
      void'(reads.add(1'b0, 0, page, 128));
      run_axi(reads);
      mirror.compare_all(reads);
    end
    goals.hit("the bytes before an unaligned start were kept", unaligned && mirror.wrong == 0);
    goals.hit("each byte was written alone and kept alone on the two DQS edges", alone == '1 && kept == '1);
  endtask
endclass

// MAP-01: the place of each address bit, with each map and each size. Reads and writes use the same map, so the data on AXI cannot
// show a wrong one. The test looks into the DRAM, at the place that the table of section 5.4 gives for one bit at a time. The
// scoreboard compares the place of every command.
class t_map extends ddr_mc_base_test;
  `uvm_component_utils(t_map)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.trefi = 4000;
  endfunction

  // The bit of the place that the address bit sets alone, from the columns of the table
  protected function void look_at(int mode, int address_bit, ref bit group, ref bit [1:0] bank, ref bit [15:0] row, ref bit [6:0] column);
    if (address_bit >= 14) row[address_bit-14] ^= 1'b1;
    else if (address_bit >= 12) bank[address_bit-12] ^= 1'b1;
    else if (mode == 0) begin
      if (address_bit == 11) group ^= 1'b1; else column[address_bit-4] ^= 1'b1;
    end else begin
      if (address_bit == 4) group ^= 1'b1; else column[address_bit-5] ^= 1'b1;
    end
    // Map 2 mixes three bits of the row into the bank and the group
    if (mode == 2 && address_bit inside {14, 15}) bank[address_bit-14] ^= 1'b1;
    if (mode == 2 && address_bit == 16) group ^= 1'b1;
  endfunction

  virtual task body();
    int sizes[3] = '{0, 1, 2}, seen = 0;
    goals.need("each address bit was tried alone with each map and size");
    sizes.shuffle();
    foreach (sizes[n]) begin
      if (n > 0) reset_block(2);
      settings.map_rows = sizes[n];
      start_dram();
      for (int mode = 0; mode < 3; mode++) begin
        change_map(mode);
        one_map(mode, 28 + settings.map_rows, seen);
      end
    end
    // The address bits, line 0, the last line and the one below 64 KiB
    goals.hit("each address bit was tried alone with each map and size", seen == 3 * (24 + 25 + 26 + 3 * 3));
  endtask

  protected task change_map(int mode);
    bit        refused;
    bit [31:0] value;
    disable_block();
    raw_access(1'b1, R_MAP, 32'(settings.map_rows << 4 | mode), 4'hf, refused, value);
    if (refused) `uvm_error("MAP_REFUSED", "the block refused a new map while it is disabled")
    resume_block();
  endtask

  protected task one_map(int mode, int address_bits, ref int seen);
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    addr_t          top = (addr_t'(1) << address_bits) - 16, single[$];
    repeat (100) void'(list.add(1'b1, $urandom_range(15), addr_t'($urandom) & top, 2));
    single = '{0, top, 32'hfff0};                      // the other line at 64 KiB is that of the address bit 16
    for (int b = 4; b < address_bits; b++) single.push_back(addr_t'(1) << b);
    single.shuffle();
    foreach (single[n]) void'(list.add(1'b1, $urandom_range(15), single[n], 2));
    run_axi(list);
    wait_served();
    clk_rst.wait_cycles(20);                           // the last data has reached the DRAM
    foreach (single[n]) begin
      axi4_mgr_item t = list.items[100 + n];
      bit           group = 0;
      bit [1:0]     bank = 0;
      bit [15:0]    row = 0;
      bit [6:0]     column = 0;
      for (int b = 4; b < 32; b++) if (single[n][b]) look_at(mode, b, group, bank, row, column);
      seen++;
      if (memory.line(group, bank, row, {column, 3'b000}) !== {t.data[1], t.data[0]})
        `uvm_error("MAP_PLACE", $sformatf("map %0d: the line %h is not in group %0d, bank %0d, row %h and column %h, where there is %h", mode, single[n], group, bank, row,
          {column, 3'b000}, memory.line(group, bank, row, {column, 3'b000})))
    end
  endtask
endclass

// ORD-02: a read of a line that has just been written, around the handshake of the response. The write is posted: its answer comes
// before its command, and four writes to other rows of the bank keep it waiting.
//
// In those rounds the last READ or WRITE before the pair is a WRITE, and a block that stays with one direction for a while serves the
// write of the pair first anyway. So there are rounds of a second kind: the block is busy with reads of open rows in another bank, and the
// write waits for its turn when the read of its line comes. Only the order of section 5.5 then keeps the read behind the write.
class t_read_after_write extends ddr_mc_observe_axi_test;
  protected axi4_mem_item target_write, target_read;

  virtual function void write(axi4_mem_item t);
    if (t.worst() != OKAY || t.beats() != 2) return;
    if (t.write && t.at.id == 8) target_write = t;
    if (!t.write && t.at.id == 9) target_read = t;
  endfunction
  protected int wanted[5] = '{0, 1, 2, 5, 20};         // cycles from the response to the address of the read

  // The second kind of rounds, as the ports show it
  protected ddr_mc_follow ports;
  protected place_t pair_place;
  protected bit     among_reads, last_was_read;        // last_was_read: the last READ or WRITE at the PHY interface was a READ
  protected int     reads_between;                     // READs of other lines since the address of the read, while the write waits. -1 if it is no such case

  `uvm_component_utils(t_read_after_write)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ports = new;
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
  endfunction

  protected task watch();
    forever begin
      ddr_mc_ports_t p;
      @(cfg.probe.cb);
      p = cfg.probe.cb.now;
      ports.step(p);
      foreach (ports.served[n]) begin
        last_was_read = !ports.served[n].write;
        if (reads_between >= 0 && last_was_read && ports.served[n].request.place != pair_place && ports.find(1'b1, pair_place, 1'b1) >= 0) reads_between++;
      end
      // The write has its response from an earlier edge when target_write is there: the monitor gives it in the cycle of its handshake
      if (among_reads && p.arvalid && p.arready && p.arid == 9)
        reads_between = last_was_read && ports.find(1'b1, pair_place, 1'b1) >= 0 && ports.is_open(pair_place) ? 0 : -1;
    end
  endtask

  virtual task body();
    addr_t          page = addr_t'($urandom) & addr_t'(32'h2fff_f000);
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    ddr_mc_mirror   mirror = new;
    int             wait_for[5] = '{12, 13, 14, 17, 32}, posted;
    bit [9:0]       met;
    goals.need("each of the five delays followed a full and a partial write"); goals.need("the write was still without its command");
    goals.need("the write waited behind a READ when the read of its line came, and the block served other reads first");
    fork watch(); join_none
    start_dram();
    void'(fill.add(1'b1, 0, page, 256));
    run_axi(fill);
    mirror.write_all(fill);
    for (int round = 0; round < 200 && (round < 60 || met != '1); round++) begin
      ddr_mc_list_seq others = ddr_mc_list_seq::type_id::create("others"), pair = ddr_mc_list_seq::type_id::create("pair"), look = ddr_mc_list_seq::type_id::create("look");
      axi4_mgr_item   w, r, l;
      int             goal = round % 5, after, before_pair;
      bit [15:0]      mask;
      bit [127:0]     old, now;
      addr_t          line = page + addr_t'(16 * $urandom_range(63));
      // The content before it, which the mirror knows, too
      l = look.add(1'b0, 0, line, 2);
      run_axi(look);
      mirror.compare(l);
      old = {l.data[1], l.data[0]};
      for (int k = 1; k <= 4; k++) void'(others.add(1'b1, k, line + addr_t'(k) * 32'h1_0000 * 4, 2));         // maps 0 to 2: the same bank and group
      w = pair.add(1'b1, 8, line, 2);
      if (round % 2) begin
        foreach (w.strb[n]) w.strb[n] = strb_t'($urandom);
        w.strb[0][0] = 1'b1; w.strb[1][7] = 1'b0;
      end
      r = pair.add(1'b0, 9, line, 2);
      r.address_wait = wait_for[goal];
      others.items.push_back(w);
      void'(pair.items.pop_front());
      before_pair = env.scoreboard.posted_reads;
      target_write = null; target_read = null;
      fork
        run_axi(others);
        run_axi(pair);
      join
      clk_rst.wait_cycles(1);
      if (target_write == null || target_read == null || target_write.at.addr != line || target_read.at.addr != line)
        `uvm_fatal("PAIR", "the AXI monitor missed the write and read of the target line")
      after = int'(target_read.address_cycle) - int'(target_write.end_cycle);
      mask = {target_write.strb[1], target_write.strb[0]};
      foreach (wanted[k]) if (after == wanted[k] && mask != 0) begin
        met[k + (mask == '1 ? 0 : 5)] = 1'b1;
        // This pair contains just one AR. The scoreboard increments posted_reads only for its own place at that AR.
        if (after > 0 && env.scoreboard.posted_reads > before_pair) posted++;
      end
      wait_for[goal] += wanted[goal] - after;
      if (wait_for[goal] < 0) wait_for[goal] = 0;
      judge(w, r, after, old);
      mirror.write(w);
    end
    pairs_among_reads(page, mirror);
    goals.hit("each of the five delays followed a full and a partial write", met == '1);
    goals.hit("the write was still without its command", posted > 0);
    `uvm_info("POSTED", $sformatf("delays after full and partial writes %b %b, %0d reads before the WRITE", met[4:0], met[9:5], posted), UVM_LOW)
  endtask

  // Section 5.5: new data when the response came at an earlier edge, else the old line or the new one, but no mix
  protected function void judge(axi4_mgr_item w, axi4_mgr_item r, int after, bit [127:0] old);
    bit [127:0] now = old;
    foreach (w.data[n]) for (int k = 0; k < 8; k++) if (w.strb[n][k]) now[64*n + 8*k +: 8] = w.data[n][8*k +: 8];
    if ({r.data[1], r.data[0]} !== now && (after > 0 || {r.data[1], r.data[0]} !== old))
      `uvm_error("READ_AFTER_WRITE", $sformatf("the read %0d cycles after the response has %h, the write brought %h, and before it there was %h", after, {r.data[1], r.data[0]}, now, old))
  endfunction

  // Reads of one line each go to one bank group, whose row is open, and TCCD_L is as long as it can be. So the requests come faster than
  // the READs, and a READ of the stream is due all the time. The read of the pair stands in the middle of the stream, and the
  // write comes shortly before it. Few enough reads stand between the two that MAX_PASS does not end the wait.
  protected task pairs_among_reads(addr_t page, ddr_mc_mirror mirror);
    limits_t        l = device_limits(1600);
    addr_t          other = page ^ addr_t'(32'h1000), lines[$];                // another bank with each map
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    int             write_wait = 30, met = 0;
    disable_block();
    l.tccd_l = 15;
    write_limits(l);
    rules.set_limits(l);
    resume_block();
    void'(fill.add(1'b1, 0, other, 128));
    run_axi(fill);
    mirror.write_all(fill);
    for (int k = 0; k < 64; k++) if (place_of(2'(settings.map_mode), other + addr_t'(16 * k)).group == place_of(2'(settings.map_mode), other).group) lines.push_back(other + addr_t'(16 * k));
    for (int round = 0; round < 60 && met < 12; round++) begin
      ddr_mc_list_seq look = ddr_mc_list_seq::type_id::create("look"), stream = ddr_mc_list_seq::type_id::create("stream"), one = ddr_mc_list_seq::type_id::create("one");
      axi4_mgr_item   w, r, l_item;
      bit [127:0]     old;
      int             after;
      addr_t          line = page + addr_t'(16 * $urandom_range(63));
      wait_served();
      // This opens both rows
      l_item = look.add(1'b0, 0, line, 2);
      void'(look.add(1'b0, 1, lines[0], 1));
      run_axi(look);
      mirror.compare(l_item);
      old = {l_item.data[1], l_item.data[0]};
      for (int k = 0; k < 24; k++)
        if (k == 14) r = stream.add(1'b0, 9, line, 2);
        else void'(stream.add(1'b0, k % 8, lines[$urandom_range(lines.size() - 1)], 1));
      w = one.add(1'b1, 8, line, 2);
      if (round % 2) begin
        foreach (w.strb[n]) w.strb[n] = strb_t'($urandom);
        w.strb[0][0] = 1'b1; w.strb[1][7] = 1'b0;
      end
      w.address_wait = write_wait; w.data_wait = write_wait;
      target_write = null; target_read = null;
      pair_place = place_of(2'(settings.map_mode), line);
      reads_between = -1; among_reads = 1'b1;
      fork
        run_axi(stream);
        run_axi(one);
      join
      clk_rst.wait_cycles(1);
      among_reads = 1'b0;
      if (target_write == null || target_read == null || target_write.at.addr != line || target_read.at.addr != line)
        `uvm_fatal("PAIR", "the AXI monitor missed the write and read of the target line")
      after = int'(target_read.address_cycle) - int'(target_write.end_cycle);
      if (after > 0 && reads_between > 0) met++;
      judge(w, r, after, old);
      mirror.write(w);
      foreach (stream.items[n]) if (stream.items[n] != r) mirror.compare(stream.items[n]);
      write_wait += after - $urandom_range(3, 1);
      if (write_wait < 0) write_wait = 0;
    end
    `uvm_info("AMONG_READS", $sformatf("in %0d rounds the read of the line came after the response, while the write waited behind READs", met), UVM_LOW)
    goals.hit("the write waited behind a READ when the read of its line came, and the block served other reads first", met >= 4);
  endtask
endclass

// CMD-04: one request that has to wait for long, and a stream to the old row or two other banks that can pass it. The bank of
// the request has just been opened and written, and TRC, TWR, TRP and TRCD are as long as they can be. The scoreboard counts the passes.
// What passes counts only where section 5.5 fixes the order: a stream in the direction of the request, or reads whose addresses
// come after the response of a write that waits.
class t_passes extends ddr_mc_observe_axi_test;
  protected addr_t row;                                // of the stream. That of the request differs in its highest bit
  protected place_t target;
  protected bit tracking, target_write, stream_write, same_bank;
  protected int targets, stream_bursts;
  protected bit [29:0] tried;                           // five settings, three direction pairs, two bank relations
  protected bit [2:0] reached;

  virtual function void write(axi4_mem_item t);
    place_t where_ = place_of(0, t.at.addr);
    if (!tracking || t.worst() != OKAY || t.beats() != 2) return;
    if (t.at.id == 1 && t.write == target_write && where_ == target) targets++;
    if (t.at.id >= 2 && t.write == stream_write && where_.row == row[29:14] &&
        ({where_.group, where_.bank} == {target.group, target.bank}) == same_bank) stream_bursts++;
  endfunction

  `uvm_component_utils(t_passes)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = 0;                             // 2 KiB lie in one row of one bank
    settings.trefi = 3000;
  endfunction

  virtual task body();
    int             most[5] = '{0, 1, 4, 16, 255};
    limits_t        l = device_limits(1600);
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    goals.need("a target was passed as often as MAX_PASS allows, for 1, 4 and 16"); goals.need("with MAX_PASS at 255 a target was passed more than 16 times");
    goals.need("reads and writes faced a stream in the same and other banks at each setting");
    row = addr_t'($urandom_range(16'h7fff)) << 14;
    start_dram();
    disable_block();
    l.twr = 31; l.trp = 31; l.trcd = 31; l.tras = 63; l.trc = 127; l.tccd_l = 4;
    write_limits(l);
    rules.set_limits(l);
    resume_block();
    for (int b = 0; b < 8; b++) begin
      void'(fill.add(1'b1, 0, row + addr_t'(b) * 32'h800, 32)); void'(fill.add(1'b1, 1, row + 32'h2000_0000 + addr_t'(b) * 32'h800, 2));
    end
    run_axi(fill);
    foreach (most[n]) begin
      int longest = -1;
      set_limit(most[n]);
      for (int kind = 0; kind < 3; kind++) for (int same = 0; same < 2; same++) begin
        int largest = -1;
        repeat (3) begin
          one_stream(kind != 0, kind == 1, 1'(same));
          if (env.scoreboard.watched_passes > largest) largest = env.scoreboard.watched_passes;
        end
        if (largest > longest) longest = largest;
        `uvm_info("PASSES", $sformatf("MAX_PASS %0d, target %s, stream %s in %s bank, target passed up to %0d times", most[n],
          kind == 0 ? "read" : "write", kind == 1 ? "writes" : "reads", same ? "the same" : "another", largest), UVM_LOW)
      end
      if (most[n] < 255 && longest != most[n]) `uvm_error("PASSES", $sformatf("no target was passed %0d times", most[n]))

      goals.hit("with MAX_PASS at 255 a target was passed more than 16 times", most[n] == 255 && longest > 16);
    end
    goals.hit("a target was passed as often as MAX_PASS allows, for 1, 4 and 16", reached == '1);
    goals.hit("reads and writes faced a stream in the same and other banks at each setting", tried == '1);
  endtask

  protected task set_limit(int most);
    bit        refused;
    bit [31:0] value;
    disable_block();
    raw_access(1'b1, R_SCHED, 32'(most), 4'hf, refused, value);
    if (refused) `uvm_error("SCHED_REFUSED", "the block refused MAX_PASS while it is disabled")
    resume_block();
  endtask

  // The rows of the stream are opened first. Then the bank of the request is written, and the request and the stream follow
  protected task one_stream(bit write, bit stream_writes, bit same);
    ddr_mc_list_seq warm = ddr_mc_list_seq::type_id::create("warm"), list = ddr_mc_list_seq::type_id::create("list"), one = ddr_mc_list_seq::type_id::create("one");
    int unsigned    bank = $urandom_range(3), other = (bank + $urandom_range(3, 1)) % 4;
    addr_t          here = row + addr_t'(bank) * 32'h1000, there = same ? here : row + addr_t'(other) * 32'h1000;
    void'(warm.add(1'b1, 0, there, 2)); void'(warm.add(1'b1, 0, there + 32'h800, 2)); void'(warm.add(1'b1, 0, here, 8));
    run_axi(warm);
    void'(one.add(write, 1, here + 32'h2000_0000, 2));
    target = place_of(0, one.items[0].at.addr);
    env.scoreboard.watch_passes(write, target);
    target_write = write; stream_write = stream_writes; same_bank = same;
    targets = 0; stream_bursts = 0; tracking = 1'b1;
    // One beat in each of two lines, so that AXI can bring a request in each cycle
    for (int k = 0; k < 40; k++) void'(list.add(stream_writes, 2 + k % 8, there + addr_t'(same ? 0 : k % 2) * 32'h800 + addr_t'(32 * $urandom_range(6)) + 8, 2));
    if (write == stream_writes) while (one.items.size() > 0) list.items.push_front(one.items.pop_back()); else run_axi(one);
    run_axi(list);
    wait_served();
    tracking = 1'b0;
    if (targets != 1 || stream_bursts != 40 || env.scoreboard.watched_passes < 0 || target.row == row[29:14])
      `uvm_error("STREAM", $sformatf("saw %0d targets and %0d bursts in the requested banks, passes %0d", targets, stream_bursts, env.scoreboard.watched_passes))
    else begin
      int limit = int'(env.scoreboard.register_value(R_SCHED));
      int setting, kind = !target_write ? 0 : stream_write ? 1 : 2;
      case (limit)
        0: setting = 0;
        1: setting = 1;
        4: setting = 2;
        16: setting = 3;
        255: setting = 4;
        default: `uvm_fatal("SCHED", "unexpected MAX_PASS in the stream")
      endcase
      if (target_write || !stream_write) tried[6*setting + 2*kind + int'(same_bank)] = 1'b1;
      if (setting inside {[1:3]} && env.scoreboard.watched_passes == limit) reached[setting-1] = 1'b1;
    end
  endtask
endclass
