// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// BAD-01 and LOG-01 with random bursts that the block refuses, most of them. They need no DRAM, so many come in a short time.
// Meanwhile software reads the log and INT_STATUS and clears them, as often as the bus allows. Many clears then meet an error at
// the same edge, and many errors come alone after a clear: an event that is lost, or that wins where it must not, shows.
class t_refused extends ddr_mc_base_test;
  protected bit answers[4];                            // the responses that the bursts have to get

  `uvm_component_utils(t_refused)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    bit traffic_done = 1'b0;
    goals.need("a clear of the log met an error"); goals.need("both responses were seen");
    settings.map_rows = $urandom_range(2);
    start_dram();
    fork
      begin
        ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
        for (int n = 0; n < 500; n++) list.items.push_back(refused_burst());
        run_axi(list);
        traffic_done = 1'b1;
      end
      while (!traffic_done) software();
      while (!traffic_done) begin
        clk_rst.wait_cycles(1);
        goals.hit("a clear of the log met an error", clear_meets_error());
      end
    join
    goals.hit("both responses were seen", answers[SLVERR] && answers[DECERR]);
  endtask

  // Another size, another type, or an address behind the end of the memory.
  protected function axi4_mgr_item refused_burst();
    axi4_mgr_item t = axi4_mgr_item::type_id::create("t");
    addr_t        size = addr_t'(32'h1000_0000) << settings.map_rows, addr = addr_t'($urandom) & (size - 1) & ~addr_t'(32'hf);
    bit           write = 1'($urandom_range(1));
    int           beats = 1 << $urandom_range(3, 1);
    case ($urandom_range(3))
      0: t.set(write, $urandom_range(15), addr, 1, $urandom_range(2));
      1: t.set(write, $urandom_range(15), addr & ~addr_t'(32'h7f), beats, 3, WRAP);
      2: t.set(write, $urandom_range(15), addr, $urandom_range(16, 1), 3, FIXED);
      3: t.set(write, $urandom_range(15), size + (addr & ~addr_t'(32'hfff)), beats);
    endcase
    answers[t.at.burst == INCR && t.at.size == 3 ? DECERR : SLVERR] = 1'b1;
    if (write) t.choose_data($urandom_range(1) * 50);
    t.address_wait = $urandom_range(2) == 0 ? $urandom_range(12) : 0;
    return t;
  endfunction

  // Offsets and values that touch the log and the interrupt alone
  protected task software();
    bit        refused;
    bit [31:0] value;
    randcase
      3: raw_access(1'b1, R_ERR_INFO, 32'($urandom_range(3, 1)), 4'hf, refused, value);
      3: raw_access(1'b1, R_INT_STATUS, 32'h1, 4'hf, refused, value);
      1: raw_access(1'b1, R_INT_ENABLE, 32'($urandom_range(7)), 4'hf, refused, value);
      2: raw_access(1'b0, R_ERR_INFO, 0, 4'hf, refused, value);
      2: raw_access(1'b0, R_ERR_ADDR, 0, 4'hf, refused, value);
      2: raw_access(1'b0, R_INT_STATUS, 0, 4'hf, refused, value);
    endcase
  endtask

  // The cycle that has just ended: a write of 1 to VALID, and the address of a burst
  protected function bit clear_meets_error();
    ddr_mc_ports_t p = cfg.probe.cb.now;
    return p.psel && p.penable && p.pwrite && p.paddr == R_ERR_INFO && p.pwdata[0] && ((p.arvalid && p.arready) || (p.awvalid && p.awready));
  endfunction
endclass
