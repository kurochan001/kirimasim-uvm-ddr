// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The sequences of the manager. A test that needs a certain burst calls set() of an item and send(). axi4_mgr_random_seq
// makes any number of legal bursts, with weights in place of constraints.
virtual class axi4_mgr_base_seq extends uvm_sequence #(axi4_mgr_item);
  function new(string name = "");
    super.new(name);
  endfunction

  // Returns when the driver has taken the burst. A write without data gets random bytes.
  task send(axi4_mgr_item t);
    if (t.write && t.data.size() == 0) t.choose_data();
    start_item(t);
    finish_item(t);
  endtask
endclass

// One burst, to its end. Look at t.completed() and t.worst() after it.
class axi4_mgr_burst_seq extends axi4_mgr_base_seq;
  axi4_mgr_item t;

  `uvm_object_utils(axi4_mgr_burst_seq)

  function new(string name = "axi4_mgr_burst_seq");
    super.new(name);
    t = axi4_mgr_item::type_id::create("t");
  endfunction

  virtual task body();
    send(t);
    t.wait_end();
  endtask
endclass

// Random legal bursts. The sequence ends with its last burst, unless stop_waiting is 1. The items stay in `sent`.
class axi4_mgr_random_seq extends axi4_mgr_base_seq;
  int unsigned  count = 100;
  addr_t        first_addr = 0, last_addr = '1;       // the first byte of each burst lies there
  bit [2**ID_W-1:0] ids = '1;                         // the IDs in use, one bit for each
  int unsigned  longest = 256;                        // beats. With 1 there is no WRAP
  // Percent of the bursts
  int unsigned  reads = 50, singles = 20, longs = 15; // longs: more than 16 beats
  int unsigned  narrow = 0, fixed = 0, wrap = 0, unaligned = 10;
  int unsigned  with_holes = 30, late_address = 30, late_data = 20;
  int unsigned  max_wait = 8;                         // cycles, of the late ones
  bit           stop_waiting;
  axi4_mgr_item sent[$];

  `uvm_object_utils(axi4_mgr_random_seq)

  function new(string name = "axi4_mgr_random_seq");
    super.new(name);
  endfunction

  virtual task body();
    if (ids == 0 || last_addr < first_addr || longest == 0 || longest > 256) `uvm_fatal("AXI4_MGR_SEQ", "the settings leave no burst")
    sent.delete();
    repeat (count) begin
      axi4_mgr_item t = axi4_mgr_item::type_id::create("t");
      choose(t);
      sent.push_back(t);
      send(t);
    end
    if (!stop_waiting) foreach (sent[n]) sent[n].wait_end();
  endtask

  protected function bit chance(int unsigned percent);
    return percent != 0 && $urandom_range(99) < percent;
  endfunction

  // A burst that would leave its 4 KiB page gets fewer beats.
  protected virtual function void choose(axi4_mgr_item t);
    int unsigned size = chance(narrow) ? $urandom_range($clog2(BYTES) - 1) : $clog2(BYTES);
    int unsigned bytes = 1 << size, beats, room, id;
    bit [1:0]    burst = chance(fixed) ? FIXED : chance(wrap) ? WRAP : INCR;
    addr_t       addr = $urandom_range(last_addr, first_addr);
    do id = $urandom_range(2**ID_W - 1); while (!ids[id]);
    beats = chance(singles) ? 1 : chance(longs) && burst == INCR ? $urandom_range(256, 17) : $urandom_range(16, 2);
    if (beats > longest) beats = $urandom_range(longest, 1);
    if (burst == WRAP) begin
      beats = beats > 8 ? 16 : beats > 4 ? 8 : beats > 2 ? 4 : 2;
      if (beats > longest) begin burst = INCR; beats = longest; end
    end
    if (burst == INCR) begin
      room = (4096 - (int'(addr[11:0]) & ~(bytes - 1))) / bytes;
      if (beats > room) beats = room;
    end
    // Down to a whole beat, but not below the range
    if ((burst == WRAP || !chance(unaligned)) && addr_t'(addr & ~addr_t'(bytes - 1)) >= first_addr) addr &= ~addr_t'(bytes - 1);
    if (burst == WRAP && (addr & addr_t'(bytes - 1)) != 0) begin burst = INCR; beats = 1; end
    t.set(!chance(reads), id, addr, beats, size, burst);
    t.cache = $urandom_range(1) ? 4'($urandom) | 4'h2 : 4'($urandom) & 4'h1;        // no allocate bit without the modifiable bit
    t.prot = 3'($urandom);
    t.address_wait = max_wait != 0 && chance(late_address) ? $urandom_range(max_wait, 1) : 0;
    t.data_wait = max_wait != 0 && chance(late_data) ? $urandom_range(max_wait, 1) : 0;
    if (t.write) t.choose_data(chance(with_holes) ? $urandom_range(100, 1) : 0);
  endfunction
endclass
