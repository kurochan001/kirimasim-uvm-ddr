// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Bursts that a test has made one by one. They go out as fast as the manager may, or each after the end of the one before.
class ddr_mc_list_seq extends axi4_mgr_base_seq;
  axi4_mgr_item items[$];
  bit           one_by_one, stop_waiting;
  bit           stop;                                  // set it before a reset: no burst goes out after that

  `uvm_object_utils(ddr_mc_list_seq)

  function new(string name = "ddr_mc_list_seq");
    super.new(name);
  endfunction

  function axi4_mgr_item add(bit write, int unsigned id, addr_t addr, int unsigned beats, int unsigned size = 3, bit [1:0] burst = INCR);
    axi4_mgr_item t = axi4_mgr_item::type_id::create("t");
    t.set(write, id, addr, beats, size, burst);
    if (write) t.choose_data();
    items.push_back(t);
    return t;
  endfunction

  virtual task body();
    foreach (items[n]) begin
      if (n >= 16) items[n-16].wait_end();
      if (stop) return;
      send(items[n]);
      if (one_by_one) items[n].wait_end();
    end
    if (!stop_waiting) foreach (items[n]) items[n].wait_end();
  endtask
endclass

// Random traffic to a few patches of memory. It writes each patch in full first, because the DRAM gives X for a byte that
// nobody has written. Few patches make many bursts meet in one line, and the places of the patches choose rows and banks.
class ddr_mc_traffic_seq extends axi4_mgr_random_seq;
  addr_t       patches[$];
  int unsigned patch_bytes = 256;                      // a power of 2, up to 4096
  bit          filled;
  bit          stop;                                   // set it before a reset: no burst goes out after that

  protected ddr_mc_list_seq fill;

  `uvm_object_utils(ddr_mc_traffic_seq)

  function new(string name = "ddr_mc_traffic_seq");
    super.new(name);
    unaligned = 20;
  endfunction

  // `rows` patches in each of `banks` banks and in both groups. The place in the row is random
  function void spread(int unsigned map_rows, int unsigned rows, int unsigned banks);
    for (int r = 0; r < rows; r++) begin
      addr_t row = addr_t'($urandom) & ((addr_t'(32'h1000_0000) << map_rows) - 1) & ~addr_t'(32'h3fff);
      for (int b = 0; b < banks; b++) patches.push_back(row | addr_t'(b) << 12 | (addr_t'($urandom_range(4095)) & ~addr_t'(patch_bytes - 1)));
    end
  endfunction

  virtual task body();
    if (!filled) begin
      fill = ddr_mc_list_seq::type_id::create("fill");
      foreach (patches[n])
        for (int at = 0; at < patch_bytes; at += 2048)  // 256 beats at most
          void'(fill.add(1'b1, n % 16, patches[n] + at, (patch_bytes - at > 2048 ? 2048 : patch_bytes - at) / BYTES));
      fill.start(m_sequencer, this);
      filled = 1'b1;
    end
    sent.delete();
    repeat (count) begin
      axi4_mgr_item t = axi4_mgr_item::type_id::create("t");
      // With so few open bursts the driver takes the next one at once, and none waits in it when a reset comes
      if (sent.size() >= 16) sent[sent.size()-16].wait_end();
      if (stop) return;
      choose(t);
      sent.push_back(t);
      send(t);
    end
    if (!stop_waiting) foreach (sent[n]) sent[n].wait_end();
  endtask

  function void stop_here();
    stop = 1'b1;
    if (fill != null) fill.stop = 1'b1;
  endfunction

  protected virtual function void choose(axi4_mgr_item t);
    addr_t patch = patches[$urandom_range(patches.size() - 1)];
    first_addr = patch; last_addr = patch + patch_bytes - 1;
    super.choose(t);
    if (t.at.burst == INCR && t.at.size == 3) begin     // it may not leave the patch
      int room = (patch_bytes - int'(t.at.addr & addr_t'(patch_bytes - 1) & ~addr_t'(7))) / BYTES;
      if (t.beats() > room) begin t.set(t.write, t.at.id, t.at.addr, room); if (t.write) t.choose_data(chance(with_holes) ? $urandom_range(100, 1) : 0); end
    end
  endfunction
endclass
