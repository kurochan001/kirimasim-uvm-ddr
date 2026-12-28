// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The manager. One process handles the five channels at each clock edge, so the order of the steps is always the same, and
// a reset is one step. Another process takes the bursts from the sequencer.
// Reads and writes go their own ways. The write data keeps the order of the write addresses, as the protocol wants, but
// does not wait for them: with a long address_wait it comes first.
class axi4_mgr_driver extends uvm_driver #(axi4_mgr_item);
  axi4_mgr_cfg cfg;

  protected axi4_mgr_item ar_todo[$], aw_todo[$], w_todo[$];             // the first one is on the bus, or the next
  protected axi4_mgr_item reads[2**ID_W][$], writes[2**ID_W][$];         // their address is taken
  protected axi4_mgr_item open[$];                                       // all that this driver has taken and not ended
  protected int           open_reads, open_writes, w_beat;
  protected int unsigned  ar_waited, aw_waited, w_waited, silence;
  protected bit           halted, in_reset = 1'b1;

  `uvm_component_utils(axi4_mgr_driver)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    idle();
    fork
      take_items();
      forever begin
        @(cfg.vif.cb);
        in_reset = cfg.vif.cb.rst_n !== 1'b1;
        if (in_reset) begin give_up(1'b1); idle(); end
        else if (halted) let_go();
        else begin
          answers(cfg.vif.cb.cycle);
          requests(cfg.vif.cb.cycle);
          watch();                        // before the next offers: once it has given up, nothing new goes out
          if (halted) let_go(); else drive();
        end
      end
    join
  endtask

  // A burst waits here for room, and for the end of a reset. Both have to hold at once: a reset ends the open bursts, and
  // the room that this makes must not let the next burst into the reset.
  protected task take_items();
    forever begin
      seq_item_port.get_next_item(req);
      wait (!in_reset && (halted || (req.write ? open_writes < cfg.max_writes : open_reads < cfg.max_reads)));
      if (req.write && (req.data.size() != req.beats() || req.strb.size() != req.beats()))
        `uvm_fatal("AXI4_MGR_DATA", {"a write without data and strobes for each beat: ", req.convert2string()})
      begin_burst(req);
      seq_item_port.item_done();
    end
  endtask

  protected function void begin_burst(axi4_mgr_item t);
    t.done = 1'b0; t.was_reset = 1'b0; t.timed_out = 1'b0;
    t.resp.delete();
    if (!t.write) t.data.delete();
    if (halted) begin t.timed_out = 1'b1; t.done = 1'b1; return; end
    open.push_back(t);
    if (t.write) begin open_writes++; aw_todo.push_back(t); w_todo.push_back(t); end
    else begin open_reads++; ar_todo.push_back(t); end
  endfunction

  protected function void end_burst(axi4_mgr_item t, int unsigned now);
    t.end_cycle = now;
    foreach (open[n]) if (open[n] == t) begin open.delete(n); break; end
    if (t.write) open_writes--; else open_reads--;
    t.done = 1'b1;
  endfunction

  // Every open burst ends without an answer.
  protected function void give_up(bit by_reset);
    foreach (open[n]) begin
      open[n].was_reset = by_reset; open[n].timed_out = !by_reset;
      open[n].end_cycle = cfg.vif.cb.cycle;
      open[n].done = 1'b1;
    end
    open.delete(); ar_todo.delete(); aw_todo.delete(); w_todo.delete();
    foreach (reads[id]) begin reads[id].delete(); writes[id].delete(); end
    open_reads = 0; open_writes = 0; w_beat = 0; ar_waited = 0; aw_waited = 0; w_waited = 0; silence = 0;
    halted = !by_reset;
  endfunction

  protected function void idle();
    cfg.vif.arvalid <= 1'b0; cfg.vif.awvalid <= 1'b0; cfg.vif.wvalid <= 1'b0; cfg.vif.rready <= 1'b0; cfg.vif.bready <= 1'b0;
    cfg.vif.arid <= '0; cfg.vif.araddr <= '0; cfg.vif.arlen <= '0; cfg.vif.arsize <= '0; cfg.vif.arburst <= '0; cfg.vif.arcache <= '0; cfg.vif.arprot <= '0;
    cfg.vif.awid <= '0; cfg.vif.awaddr <= '0; cfg.vif.awlen <= '0; cfg.vif.awsize <= '0; cfg.vif.awburst <= '0; cfg.vif.awcache <= '0; cfg.vif.awprot <= '0;
    cfg.vif.wdata <= '0; cfg.vif.wstrb <= '0; cfg.vif.wlast <= 1'b0;
  endfunction

  // Answers come before the handshakes of the requests: one in the cycle of its request is too early. An answer that no
  // burst waits for is left to the interface and the monitor, which report it.
  protected function void answers(int unsigned now);
    axi4_mgr_item t;
    if (cfg.vif.cb.bvalid === 1'b1 && cfg.vif.cb.bready === 1'b1 && writes[id_t'(cfg.vif.cb.bid)].size() > 0) begin
      t = writes[id_t'(cfg.vif.cb.bid)][0];
      if (!in_data(t)) begin
        void'(writes[t.at.id].pop_front());
        t.resp = new[1]; t.resp[0] = cfg.vif.cb.bresp;
        end_burst(t, now);
      end
    end
    if (cfg.vif.cb.rvalid === 1'b1 && cfg.vif.cb.rready === 1'b1 && reads[id_t'(cfg.vif.cb.rid)].size() > 0) begin
      int n;
      t = reads[id_t'(cfg.vif.cb.rid)][0];
      n = t.data.size();
      t.data = new[n + 1](t.data); t.resp = new[n + 1](t.resp);
      t.data[n] = cfg.vif.cb.rdata; t.resp[n] = cfg.vif.cb.rresp;
      if (n == 0) t.first_cycle = now;
      t.last_cycle = now;
      if (n == int'(t.at.len)) begin void'(reads[t.at.id].pop_front()); end_burst(t, now); end
    end
  endfunction

  // Data of this write is still to come
  protected function bit in_data(axi4_mgr_item t);
    foreach (w_todo[n]) if (w_todo[n] == t) return 1'b1;
    return 1'b0;
  endfunction

  protected function void requests(int unsigned now);
    axi4_mgr_item t;
    if (cfg.vif.cb.arvalid === 1'b1 && cfg.vif.cb.arready === 1'b1) begin
      t = ar_todo.pop_front(); t.address_cycle = now; ar_waited = 0;
      reads[t.at.id].push_back(t);
    end
    if (cfg.vif.cb.awvalid === 1'b1 && cfg.vif.cb.awready === 1'b1) begin
      t = aw_todo.pop_front(); t.address_cycle = now; aw_waited = 0;
      writes[t.at.id].push_back(t);
    end
    if (cfg.vif.cb.wvalid === 1'b1 && cfg.vif.cb.wready === 1'b1) begin
      t = w_todo[0];
      if (w_beat == 0) t.first_cycle = now;
      t.last_cycle = now;
      w_beat++;
      if (w_beat == t.beats()) begin void'(w_todo.pop_front()); w_beat = 0; w_waited = 0; end
    end
  endfunction

  // The signals for the next cycle. What is offered and not taken stays as it is.
  protected function void drive();
    int unsigned next = cfg.vif.cb.cycle + 1;
    axi4_mgr_item t;
    if (!waits(cfg.vif.cb.arvalid, cfg.vif.cb.arready)) begin
      cfg.vif.arvalid <= 1'b0;
      if (ar_todo.size() > 0 && ar_waited++ >= ar_todo[0].address_wait) begin
        t = ar_todo[0]; t.valid_cycle = next;
        cfg.vif.arvalid <= 1'b1; cfg.vif.arcache <= t.cache; cfg.vif.arprot <= t.prot;
        cfg.vif.arid <= t.at.id; cfg.vif.araddr <= t.at.addr; cfg.vif.arlen <= t.at.len; cfg.vif.arsize <= t.at.size; cfg.vif.arburst <= t.at.burst;
      end
    end
    if (!waits(cfg.vif.cb.awvalid, cfg.vif.cb.awready)) begin
      cfg.vif.awvalid <= 1'b0;
      if (aw_todo.size() > 0 && aw_waited++ >= aw_todo[0].address_wait) begin
        t = aw_todo[0]; t.valid_cycle = next;
        cfg.vif.awvalid <= 1'b1; cfg.vif.awcache <= t.cache; cfg.vif.awprot <= t.prot;
        cfg.vif.awid <= t.at.id; cfg.vif.awaddr <= t.at.addr; cfg.vif.awlen <= t.at.len; cfg.vif.awsize <= t.at.size; cfg.vif.awburst <= t.at.burst;
      end
    end
    if (!waits(cfg.vif.cb.wvalid, cfg.vif.cb.wready)) begin
      cfg.vif.wvalid <= 1'b0;
      if (w_todo.size() > 0 && (w_beat > 0 || w_waited++ >= w_todo[0].data_wait) && go(cfg.w_stall)) begin
        t = w_todo[0];
        cfg.vif.wvalid <= 1'b1;
        cfg.vif.wdata <= t.data[w_beat]; cfg.vif.wstrb <= t.strb[w_beat]; cfg.vif.wlast <= w_beat == t.beats() - 1;
      end
    end
    cfg.vif.rready <= go(cfg.r_stall) && (!cfg.ready_after_valid || waits(cfg.vif.cb.rvalid, cfg.vif.cb.rready));
    cfg.vif.bready <= go(cfg.b_stall) && (!cfg.ready_after_valid || waits(cfg.vif.cb.bvalid, cfg.vif.cb.bready));
  endfunction

  // After the driver has given up: what it offers stays until it is taken, once, and nothing new follows. READY is 1, so that
  // the other side can end its answers. A write that lacks beats stays open there until the reset.
  protected function void let_go();
    if (!waits(cfg.vif.cb.arvalid, cfg.vif.cb.arready)) cfg.vif.arvalid <= 1'b0;
    if (!waits(cfg.vif.cb.awvalid, cfg.vif.cb.awready)) cfg.vif.awvalid <= 1'b0;
    if (!waits(cfg.vif.cb.wvalid, cfg.vif.cb.wready)) cfg.vif.wvalid <= 1'b0;
    cfg.vif.rready <= 1'b1; cfg.vif.bready <= 1'b1;
  endfunction

  protected function void watch();
    bit moved = (cfg.vif.cb.arvalid === 1'b1 && cfg.vif.cb.arready === 1'b1) || (cfg.vif.cb.awvalid === 1'b1 && cfg.vif.cb.awready === 1'b1) ||
                (cfg.vif.cb.wvalid === 1'b1 && cfg.vif.cb.wready === 1'b1) || (cfg.vif.cb.rvalid === 1'b1 && cfg.vif.cb.rready === 1'b1) ||
                (cfg.vif.cb.bvalid === 1'b1 && cfg.vif.cb.bready === 1'b1);
    silence = moved || open.size() == 0 ? 0 : silence + 1;
    if (cfg.max_silence == 0 || silence < cfg.max_silence) return;
    `uvm_error("AXI4_MGR_STUCK", $sformatf("no handshake for %0d cycles with %0d bursts open, the oldest: %s", silence, open.size(), open[0].convert2string()))
    give_up(1'b0);
  endfunction

  protected function bit go(int unsigned stall);
    return stall == 0 || $urandom_range(99) >= stall;
  endfunction

  protected function bit waits(logic valid, logic ready);
    return valid === 1'b1 && ready !== 1'b1;
  endfunction
endclass
