// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Step D6, the refresh of the whole block: the items REF-03 and REF-06. For REF-03 and REF-05 there is also mc_refresh alone,
// tb/blocks/mc_refresh_test_pkg.sv.

// REF-03: requests wait all the time, for each value of POSTPONE. The scoreboard judges the debt and the deadline to the cycle. The test counts
// from the ports once more: the refreshes that are due and have no REFRESH, what the block sends while they are too many, and the REFRESH.
class t_postpone_all extends ddr_mc_stream_test;
  protected ddr_mc_follow ports;
  protected int           urgent_since = -1, last_refresh = -1000, most, trfc_cycles;
  protected bit           measuring, waited;           // waited: a request waited with a debt of POSTPONE

  `uvm_component_utils(t_postpone_all)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ports = new;
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
    settings.trefi = 200;
    settings.postpone = 0;
  endfunction

  protected function string goal(int postpone);
    return $sformatf("with POSTPONE %0d the debt %0d waited, and the debt %0d did not", postpone, postpone, postpone + 1);
  endfunction

  protected task watch();
    forever begin
      @(cfg.probe.cb);
      ports.step(cfg.probe.cb.now);
      if (measuring) look();
    end
  endtask

  // Section 5.8. The edge at which the refresh becomes urgent begins the cycle `urgent_since`
  protected function void look();
    int owed = ports.owed();
    if (owed > most) most = owed;
    if (owed > ports.postpone && urgent_since < 0) urgent_since = ports.cycle;
    foreach (ports.commands[n]) begin
      if (ports.commands[n].kind inside {ddr_pkg::ACTIVATE, ddr_pkg::READ, ddr_pkg::WRITE} && urgent_since >= 0 && ports.cycle - urgent_since >= 3)
        `uvm_error("NOT_STOPPED", $sformatf("a %0s %0d cycles after the refresh became urgent", ports.commands[n].kind.name(), ports.cycle - urgent_since))
      if (ports.commands[n].kind == ddr_pkg::REFRESH) last_refresh = ports.cycle;
    end
    if (ports.owed() == ports.postpone && ports.queue[0].size() + ports.queue[1].size() > 0) waited = 1'b1;
    if (ports.owed() <= ports.postpone) urgent_since = -1;
    // 40 cycles from the edge, or from the end of the TRFC of the REFRESH before it
    if (urgent_since >= 0 && ports.cycle - urgent_since > 40 && ports.cycle - last_refresh > 40 + trfc_cycles)
      `uvm_error("DEADLINE", $sformatf("the refresh is urgent since %0d cycles, and no REFRESH came", ports.cycle - urgent_since))
  endfunction

  virtual task body();
    bit        refused;
    bit [31:0] value;
    limits_t   l = device_limits(1600);
    trfc_cycles = (l.trfc + 3) / 4;
    for (int p = 0; p < 8; p++) goals.need(goal(p));
    fork watch(); join_none
    start_dram();
    for (int p = 0; p < 8; p++) begin
      disable_block();
      raw_access(1'b1, R_REFRESH, 32'(p) << 16 | 32'(settings.trefi), 4'hf, refused, value);
      if (refused) `uvm_error("REFRESH_REFUSED", "the block refused a POSTPONE while it is disabled")
      resume_block();
      most = 0; waited = 1'b0; urgent_since = -1;
      start_stream();
      measuring = 1'b1;
      clk_rst.wait_cycles((p + 5) * settings.trefi);
      measuring = 1'b0;
      end_stream();
      if (most > p + 1) `uvm_error("DEBT", $sformatf("with POSTPONE %0d there were %0d refreshes due at one time", p, most))
      goals.hit(goal(p), most == p + 1 && waited);
    end
  endtask
endclass

// REF-06: a REFRESH takes four intervals, so refreshes get lost. The DRAM still allows it: the pins keep every rule of the device, and the
// test switches no checker off. No request comes in this time, because a refresh that is always urgent would let none pass.
class t_lost_refreshes extends ddr_mc_watch_test;
  protected int due, debt_now;

  localparam int INTERVAL = 64, LONG_TRFC = 1023;

  `uvm_component_utils(t_lost_refreshes)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void look(ddr_mc_ports_t p);
  endfunction

  protected task read_status(output int debt, output bit late);
    bit        refused;
    bit [31:0] value;
    raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, 0);
    debt = int'(value[7:4]);
    if (debt > 9) `uvm_error("DEBT", $sformatf("STATUS.REF_DEBT is %0d", debt))
    raw_access(1'b0, R_INT_STATUS, 0, 4'hf, refused, value, 0);
    late = value[1];
  endtask

  protected task clear_late();
    bit        refused;
    bit [31:0] value;
    raw_access(1'b1, R_INT_STATUS, 32'h2, 4'hf, refused, value, 0);
    if (refused) `uvm_error("REFUSED", "the block refused a write of INT_STATUS")
  endtask

  protected task until_cycle(int cycle);
    while (ports.cycle < cycle) clk_rst.wait_cycles(1);
  endtask

  virtual task body();
    limits_t   l = device_limits(1600), slow = l;
    bit        refused, late;
    bit [31:0] value;
    bit        together;
    int        debt, cycles_long = (LONG_TRFC + 3) / 4, from, rounds = 0, met = 0, ends;
    ddr_mc_list_seq first = ddr_mc_list_seq::type_id::create("first"), last = ddr_mc_list_seq::type_id::create("last");
    ddr_mc_mirror   mirror = new;
    goals.need("an interval ended while the debt was 9"); goals.need("REF_LATE stayed 0 after the clear while the debt stayed 9"); goals.need("REF_LATE came again after the debt had fallen");
    start_dram();
    for (int n = 0; n < 16; n++) void'(first.add(1'b1, n, addr_t'(n) * 32'h0123_4560 & 32'h3fff_ff80, 4));
    run_axi(first);
    mirror.write_all(first);
    disable_block();
    slow.trfc = LONG_TRFC;
    write_limits(slow);
    raw_access(1'b1, R_REFRESH, 32'($urandom_range(7)) << 16 | 32'(INTERVAL), 4'hf, refused, value);
    if (refused) `uvm_error("REFRESH_REFUSED", "the block refused an interval of 64 cycles while it is disabled")
    clear_late();
    enable_block();
    while (!ports.enabled) clk_rst.wait_cycles(1);     // the follower sees an access one cycle after it
    from = ports.first;
    while (ports.cycle < from + 40 * INTERVAL) begin
      int refreshes_then = ports.refreshes, sent_at;
      while (ports.refreshes == refreshes_then) clk_rst.wait_cycles(1);
      sent_at = ports.cycle;
      // An interval ends within 64 cycles, and the next REFRESH comes in 256
      until_cycle(sent_at + 80);
      read_status(debt, late);
      if (debt < 9) continue;                          // the debt still grows
      // The REFRESH retires its refresh in its cycle or up to 3 cycles before. When an interval ends on that edge, the debt stays 9 and does not
      // become 9 again. The ports do not show the edge, so with an interval that ends in these cycles both answers are right
      together = (sent_at - from) % INTERVAL <= 3;
      if (together) met++;
      if (!late && !together)
        `uvm_error("REF_LATE", $sformatf("the debt became 9 again %0d cycles after a REFRESH, and REF_LATE is 0 in cycle %0d", INTERVAL - (sent_at - from) % INTERVAL, ports.cycle))
      goals.hit("REF_LATE came again after the debt had fallen", rounds > 0 && late);
      rounds++;
      clear_late();
      ends = (ports.cycle - from) / INTERVAL;
      until_cycle(sent_at + cycles_long - 30);         // the next REFRESH has not lowered the debt yet
      read_status(debt, late);
      if (debt != 9) `uvm_error("DEBT", $sformatf("the debt is %0d, and no REFRESH has come since it was 9", debt))
      if (late) `uvm_error("REF_LATE", "REF_LATE came again while the debt stayed 9")
      goals.hit("an interval ended while the debt was 9", (ports.cycle - from) / INTERVAL > ends);
      goals.hit("REF_LATE stayed 0 after the clear while the debt stayed 9", !late);
    end
    `uvm_info("LOST", $sformatf("%0d cycles, %0d REFRESH commands, and a debt of 9 after %0d of them, %0d with the end of an interval at the REFRESH", ports.cycle - from, ports.sent, rounds, met), UVM_LOW)
    disable_block();
    write_limits(l);
    raw_access(1'b1, R_REFRESH, 32'h7_0618, 4'hf, refused, value);
    resume_block();
    // The DRAM has kept what it had
    foreach (first.items[n]) void'(last.add(1'b0, n, first.items[n].at.addr, 4));
    run_axi(last);
    mirror.compare_all(last);
  endtask
endclass
