// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Tests for the items that hold in every test: the assertions of the bus interfaces, ddr_rules and the scoreboard judge them all
// the time. What an item still needs is proof that the cases it names have come. Each class here runs the random traffic and
// looks at the ports for the cases of one item, those of its column "to cover".
virtual class ddr_mc_goal_test extends t_random;
  protected int slot;                                  // of phase 0 of the cycle that look() gets

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    fork
      forever begin
        @(cfg.probe.cb);
        slot += 4;
        if (cfg.probe.cb.now.rst_n === 1'b1) look(cfg.probe.cb.now);
      end
    join_none
    super.body();
  endtask

  pure virtual function void look(ddr_mc_ports_t p);
endclass

// APB-01
class t_apb_rules extends ddr_mc_goal_test;
  protected bit access_ended;

  `uvm_component_utils(t_apb_rules)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    goals.need("a read was refused"); goals.need("a write was refused"); goals.need("an access followed another one without a gap");
    super.body();
    refused_access(1'b0); refused_access(1'b1);
  endtask

  // Refused accesses come between the others, and one of each kind at the end
  protected virtual task something_of_software();
    if ($urandom_range(2) == 0) refused_access(1'($urandom_range(1)));
    else super.something_of_software();
  endtask

  // An offset without a register, or a write that has not all its strobes
  protected task refused_access(bit write);
    bit        refused;
    bit [31:0] value;
    if (write && $urandom_range(1)) raw_access(1'b1, R_SCHED, $urandom, 4'($urandom_range(14)), refused, value);
    else raw_access(write, 12'(4 * $urandom_range('h3ff, 'h1c)), $urandom, 4'hf, refused, value);
    if (!refused) `uvm_error("APB_REFUSED", $sformatf("the block takes a %0s that it has to refuse", write ? "write" : "read"))
  endtask

  virtual function void look(ddr_mc_ports_t p);
    goals.hit("a read was refused", p.psel && p.penable && p.pslverr && !p.pwrite);
    goals.hit("a write was refused", p.psel && p.penable && p.pslverr && p.pwrite);
    goals.hit("an access followed another one without a gap", access_ended && p.psel && !p.penable);
    access_ended = p.psel && p.penable && p.pready;
  endfunction
endclass

// AXI-05
class t_axi_rules extends ddr_mc_goal_test;
  protected bit [1:0] refused;                         // a read, and a write

  `uvm_component_utils(t_axi_rules)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    cfg.axi.r_stall = $urandom_range(70, 20);
    cfg.axi.b_stall = $urandom_range(70, 20);
  endfunction

  virtual task body();
    goals.need("a beat of read data waited for RREADY"); goals.need("a response waited for BREADY"); goals.need("a refused read and a refused write had their responses");
    super.body();
    goals.hit("a refused read and a refused write had their responses", refused == 2'b11);
  endtask

  virtual function void look(ddr_mc_ports_t p);
    goals.hit("a beat of read data waited for RREADY", p.rvalid && !p.rready);
    goals.hit("a response waited for BREADY", p.bvalid && !p.bready);
    if (p.rvalid && p.rresp[1]) refused[0] = 1'b1;
    if (p.bvalid && p.bresp[1]) refused[1] = 1'b1;
  endfunction
endclass

// PHY-01
class t_codes extends ddr_mc_goal_test;
  protected bit [3:0] phases[ddr_pkg::command_e];

  `uvm_component_utils(t_codes)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    ddr_pkg::command_e all[8] = '{ddr_pkg::ACTIVATE, ddr_pkg::READ, ddr_pkg::WRITE, ddr_pkg::PRECHARGE, ddr_pkg::PRECHARGE_ALL, ddr_pkg::REFRESH, ddr_pkg::MRS, ddr_pkg::ZQCL};
    bit phase_0 = 1'b1, each = 1'b1;
    goals.need("each command stood in phase 0"); goals.need("ACTIVATE, READ, WRITE and PRECHARGE stood in each phase");
    super.body();
    foreach (all[n]) begin
      if (!phases.exists(all[n])) phases[all[n]] = '0;
      if (!phases[all[n]][0]) phase_0 = 1'b0;
      if (n < 4 && phases[all[n]] != '1) each = 1'b0;
      `uvm_info("PHASES", $sformatf("%0s in the phases %b", all[n].name(), phases[all[n]]), UVM_LOW)
    end
    goals.hit("each command stood in phase 0", phase_0);
    goals.hit("ACTIVATE, READ, WRITE and PRECHARGE stood in each phase", each);
  endtask

  virtual function void look(ddr_mc_ports_t p);
    for (int phase = 0; phase < 4; phase++) begin
      command_t c = command_in(p, phase);
      if (c.kind inside {ddr_pkg::DES, ddr_pkg::NONE}) continue;
      if (!phases.exists(c.kind)) phases[c.kind] = '0;
      phases[c.kind][phase] = 1'b1;
    end
  endfunction
endclass

// PHY-03
class t_data_slots extends ddr_mc_goal_test;
  protected int last[2] = '{-100, -100};               // the last READ and the last WRITE

  `uvm_component_utils(t_data_slots)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    goals.need("the data of two WRITE commands had no gap"); goals.need("the data of two READ commands had no gap");
    goals.need("a written line lay in two cycles"); goals.need("a read line lay in two cycles");
    super.body();
  endtask

  virtual function void look(ddr_mc_ports_t p);
    int latency[2] = '{int'(env.scoreboard.register_value(R_LAT) & 32'h1f), int'(env.scoreboard.register_value(R_LAT) >> 8 & 32'h1f)};
    for (int phase = 0; phase < 4; phase++) begin
      command_t c = command_in(p, phase);
      bit       write = c.kind == ddr_pkg::WRITE;
      if (!(c.kind inside {ddr_pkg::READ, ddr_pkg::WRITE})) continue;
      goals.hit(write ? "the data of two WRITE commands had no gap" : "the data of two READ commands had no gap", slot + phase - last[write] == 4);
      goals.hit(write ? "a written line lay in two cycles" : "a read line lay in two cycles", (phase + latency[write]) % 4 != 0);
      last[write] = slot + phase;
    end
  endfunction
endclass

// ORD-01
class t_requests extends ddr_mc_goal_test;
  protected bit [27:0] lines[$];                       // of the last addresses

  `uvm_component_utils(t_requests)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.max_pass = 0;                             // any other order of two requests is then an error that the ports show
  endfunction

  virtual task body();
    goals.need("a burst began in the middle of a line"); goals.need("a burst ended in the middle of a line"); goals.need("two bursts in a row began in the same line");
    super.body();
  endtask

  virtual function void look(ddr_mc_ports_t p);
    if (p.arvalid && p.arready) take(p.araddr, p.arlen, p.arsize, p.arburst);
    if (p.awvalid && p.awready) take(p.awaddr, p.awlen, p.awsize, p.awburst);
  endfunction

  protected function void take(bit [31:0] addr, bit [7:0] len, bit [2:0] size, bit [1:0] burst);
    if (size != 3 || burst != INCR || !inside_memory(2'(settings.map_rows), addr)) return;
    goals.hit("a burst began in the middle of a line", addr[3]);
    goals.hit("a burst ended in the middle of a line", addr[3] == len[0]);
    goals.hit("two bursts in a row began in the same line", lines.size() > 0 && lines[$] == addr[31:4]);
    lines.push_back(addr[31:4]);
    if (lines.size() > 4) void'(lines.pop_front());
  endfunction
endclass

// CMD-01. The many rows make each burst slow, so there are fewer
class t_banks extends ddr_mc_goal_test;
  protected bit [7:0] open, opened, closed;

  `uvm_component_utils(t_banks)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    goals.need("each bank was opened and closed"); goals.need("all eight banks were open at one time");
    super.body();
    goals.hit("each bank was opened and closed", opened == '1 && closed == '1);
  endtask

  virtual function void choose();
    super.choose();
    bursts = 270;
  endfunction

  protected virtual function void shape(ddr_mc_traffic_seq traffic);
    traffic.patches.delete();
    traffic.patch_bytes = 128; traffic.longs = 0; traffic.count = bursts / 3;
    traffic.spread(settings.map_rows, 3, 4);
  endfunction

  virtual function void look(ddr_mc_ports_t p);
    for (int phase = 0; phase < 4; phase++) begin
      command_t c = command_in(p, phase);
      bit [7:0] bank = 8'h1 << {c.group, c.bank};
      case (c.kind)
        ddr_pkg::ACTIVATE:      begin open |= bank; opened |= bank; end
        ddr_pkg::PRECHARGE:     begin closed |= open & bank; open &= ~bank; end
        ddr_pkg::PRECHARGE_ALL: begin closed |= open; open = '0; end
        default: ;
      endcase
      goals.hit("all eight banks were open at one time", open == '1);
    end
  endfunction
endclass

// STAT-01: the scoreboard judges each read of a counter. At the end each one is above 0, and software adds a REFRESH of its own
class t_counters extends t_random;
  `uvm_component_utils(t_counters)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    ddr_mc_traffic_seq traffic = ddr_mc_traffic_seq::type_id::create("traffic");
    bit [31:0]         value, was;
    bit                refused;
    int                above = 0, error;
    goals.need("each counter was above 0"); goals.need("a REFRESH of software was counted");
    super.body();
    // The software of t_random may have cleared the counters after the last burst
    traffic.count = 60; traffic.longest = 8; traffic.spread(settings.map_rows, 2, 4);
    run_axi(traffic);
    clk_rst.wait_cycles(2 * settings.trefi);
    for (int n = 0; n < 5; n++) begin
      raw_access(1'b0, R_STAT_RD + 12'(4 * n), 0, 4'hf, refused, value);
      if (value > 0) above++;
    end
    goals.hit("each counter was above 0", above == 5);
    disable_block();
    raw_access(1'b0, R_STAT_REF, 0, 4'hf, refused, was);
    env.sw.refresh(settings.speed, 1, error);
    raw_access(1'b0, R_STAT_REF, 0, 4'hf, refused, value);
    if (error != 0 || value != was + 1) `uvm_error("STAT_REF", $sformatf("STAT_REF goes from %0d to %0d with one REFRESH of software", was, value))
    goals.hit("a REFRESH of software was counted", value == was + 1);
    resume_block();
  endtask
endclass
