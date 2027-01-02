// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The items of the priorities 2 and 3 for the registers, the error log, the interrupt and the counters (chapters 4 and 6, sections 5.9
// and 5.10). Most of these tests step an access on APB over an event of the block, one cycle further in each round. The cycles come
// from the ports, and each result is judged by the distance that a round really had. A distance that did not come leaves a goal open.

virtual class ddr_mc_step_test extends ddr_mc_directed_test;
  localparam int LATER = 14;                           // cycles that an address waits, so that an access can end before its handshake
  localparam int TRIES = 6;                            // rounds for one distance

  typedef struct packed {
    bit        write;
    bit [1:0]  resp;
    bit [3:0]  id;
    bit [31:0] addr;
  } error_t;

  protected int cycle;
  protected int taken[2] = '{-1, -1};                  // the last address handshake, of a read and of a write
  protected int accessed = -1;                         // the end of the last access on APB
  protected int irq_rose = -1, irq_rises;
  protected int commanded = -1, enabled_at = -1;       // the last accepted writes to SW_CMD and of 1 to CTRL
  protected int command_at[ddr_pkg::command_e];        // the last command of each kind at the PHY interface
  protected int read_cycle[$], read_debt[$], refreshed[$];                       // the reads of STATUS and the REFRESH commands since the last enable
  protected int gap = LATER;                           // cycles before an access that ends in the cycle of the handshake

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  protected task watch_cycles();
    bit irq;
    forever begin
      ddr_mc_ports_t p;
      @(cfg.probe.cb);
      p = cfg.probe.cb.now;
      cycle++;
      if (p.arvalid && p.arready) taken[0] = cycle;
      if (p.awvalid && p.awready) taken[1] = cycle;
      if (p.psel && p.penable && p.pready) begin
        accessed = cycle;
        if (p.rst_n && p.pwrite && !p.pslverr && p.paddr == R_SW_CMD) commanded = cycle;
        if (p.rst_n && p.pwrite && !p.pslverr && p.paddr == R_CTRL && p.pwdata[0]) begin
          enabled_at = cycle;
          read_cycle.delete(); read_debt.delete(); refreshed.delete();
        end
        if (p.rst_n && !p.pwrite && !p.pslverr && p.paddr == R_STATUS) begin read_cycle.push_back(cycle); read_debt.push_back(int'(p.prdata[7:4])); end
      end
      if (p.irq && !irq) begin irq_rose = cycle; irq_rises++; end
      irq = p.irq;
      if (p.phy_cs_n !== 4'hf) for (int phase = 0; phase < 4; phase++) begin
        ddr_pkg::command_e kind = command_in(p, phase).kind;
        if (kind != ddr_pkg::DES) command_at[kind] = cycle;
        if (kind == ddr_pkg::REFRESH) refreshed.push_back(cycle);
      end
      look(p);
    end
  endtask

  // Each read of STATUS from an enable up to the cycle `last`. The debt is the number of the intervals that have ended, less that of the
  // REFRESH commands. A unit retires up to 3 cycles before its command (5.8#2), and in these cycles both numbers are right. `before_`
  // and `after_`: a read came in the last cycle of an interval and in the first one after it, and the debt was certain.
  protected function void judge_debts(int interval, int last, output bit before_, output bit after_);
    foreach (read_cycle[k]) if (read_cycle[k] <= last) begin
      int due = (read_cycle[k] - enabled_at - 1) / interval, paid = 0, soon = 0, from_edge = (read_cycle[k] - enabled_at - 1) % interval;
      foreach (refreshed[r]) begin paid += int'(refreshed[r] <= read_cycle[k]); soon += int'(refreshed[r] > read_cycle[k] && refreshed[r] <= read_cycle[k] + 3); end
      if (read_debt[k] != due - paid && (soon == 0 || read_debt[k] != due - paid - soon))
        `uvm_error("DEBT_CYCLE", $sformatf("STATUS.REF_DEBT is %0d, %0d cycles after an interval has ended, with %0d intervals and %0d REFRESH commands", read_debt[k], from_edge, due, paid))
      else if (soon == 0 && due > 0) begin
        before_ |= from_edge == interval - 1; after_ |= from_edge == 0;
      end
    end
  endfunction

  // For what a test wants to see beside this
  protected virtual function void look(ddr_mc_ports_t p);
  endfunction

  // Starts the bursts and one access, so that the access ends `distance` cycles after the address handshake. The time from the start
  // to the handshake is not known beforehand, so each round corrects the next one. `got` is the distance that came.
  protected task step_access(ddr_mc_list_seq list, int distance, bit write, bit [11:0] offset, bit [31:0] data, output int got, output bit [31:0] value);
    bit refused;
    foreach (list.items[n]) list.items[n].address_wait = LATER;
    fork
      run_axi(list);
      raw_access(write, offset, data, 4'hf, refused, value, gap + distance);
    join
    clk_rst.wait_cycles(1);
    if (refused) `uvm_error("REG_REFUSED", $sformatf("the access to %h beside an address is refused", offset))
    got = accessed - taken[list.items[0].write];
    gap += distance - got;
    if (gap < 4) gap = 4;
  endtask

  // The access of a step, some cycles after the one before it
  protected task access_after(int idle, bit [11:0] offset, bit [31:0] data);
    bit        refused;
    bit [31:0] value;
    raw_access(1'b1, offset, data, 4'hf, refused, value, idle);
    if (refused) `uvm_error("REG_REFUSED", $sformatf("the write of %h to %h is refused", data, offset))
  endtask

  // STATUS.BUSY is 0, as software sees it
  protected task wait_idle();
    bit        refused;
    bit [31:0] value;
    repeat (longest_wait) begin
      raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, 0);
      if (!value[0]) return;
    end
    `uvm_error("HANG", "STATUS.BUSY stays 1")
  endtask

  // Refused bursts (section 6.2) ---------------------------------------------------------------------------------------------

  protected function error_t random_error(bit write, bit [1:0] resp);
    error_t e;
    e.write = write; e.resp = resp; e.id = 4'($urandom); e.addr = $urandom;
    e.addr[31:30] = resp == DECERR ? 2'($urandom_range(3, 1)) : 2'd0;      // the memory has 1 GiB
    return e;
  endfunction

  // Every field has another value, and of ID and ERR_ADDR each bit that may
  protected function error_t other_error(error_t e);
    error_t o;
    o.write = !e.write; o.resp = e.resp == DECERR ? SLVERR : DECERR; o.id = ~e.id; o.addr = ~e.addr;
    o.addr[31:30] = o.resp == DECERR ? 2'($urandom_range(3, 1)) : 2'd0;
    return o;
  endfunction

  protected function void add_error(ddr_mc_list_seq list, error_t e);
    void'(list.add(e.write, e.id, e.addr, 1, e.resp == DECERR ? 3 : $urandom_range(2), INCR));
  endfunction

  protected function ddr_mc_list_seq one_error(error_t e);
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    add_error(list, e);
    return list;
  endfunction

  protected task cause(error_t e);
    run_axi(one_error(e));
  endtask

  // The whole log
  protected task expect_log(error_t e, bit overflow, bit valid, string when_);
    expect_read(R_ERR_INFO, {16'h0, e.id, 2'b00, e.resp, 3'b000, e.write, 2'b00, overflow, valid}, when_);
    expect_read(R_ERR_ADDR, e.addr, when_);
  endtask
endclass

// APB-02: STATUS.REF_DEBT in each cycle around the end of an interval, a write and a read of the same register in the next access, and
// writes whose last edge is that of a reset. A TRFC longer than the interval keeps the block from paying at once. So the debt grows
// alone at the edge, and the cycle of this edge is known: the intervals follow each other from the enable on (5.8#1).
class t_access_cycle extends ddr_mc_step_test;
  protected int        tick;                           // the cycles of an interval
  protected bit        reset_edge[bit [11:0]];         // the registers with an accepted write whose last edge was a reset

  `uvm_component_utils(t_access_cycle)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = $urandom_range(230, 200);
  endfunction

  protected virtual function void look(ddr_mc_ports_t p);
    if (!p.rst_n && p.psel && p.penable && p.pwrite && p.pstrb == 4'hf) reset_edge[p.paddr] = 1'b1;
  endfunction

  virtual task body();
    goals.need("the debt was read in the cycle before and in the cycle after a change");
    goals.need("a write to SCHED and one to CTRL ended at a reset edge");
    goals.need("each setting was read in the access after its write");
    fork watch_cycles(); join_none
    next_access();
    start_dram();
    disable_block();
    step_debt();
    write_at_reset(R_SCHED, 32'h5a, 1);
    write_at_reset(R_SCHED, 32'hff, 3);
    start_dram();
    disable_block();
    write_at_reset(R_CTRL, 32'h1, 1);
    // An enable that had survived would send a REFRESH, and the scoreboard says so
    clk_rst.wait_cycles(2 * tick);
    expect_reset_values("some time after a write to CTRL at a reset edge");
    start_dram();                                      // the counters at the end of the test need a block that works
    goals.hit("a write to SCHED and one to CTRL ended at a reset edge", reset_edge.exists(R_SCHED) && reset_edge.exists(R_CTRL));
  endtask

  // A write is visible in the next access, without a cycle between them
  protected task next_access();
    bit [31:0] words[bit [11:0]];
    bit        refused;
    bit [31:0] value;
    int        same = 0;
    words[R_SCHED] = 32'h35; words[R_MAP] = 32'h12; words[R_REFRESH] = 32'h2_1234; words[R_TIM0] = 32'h0a2b_1213; words[R_TIM1] = 32'h0155_1433;
    words[R_TIM2] = 32'h0009_2a98; words[R_TIM3] = 32'h0c57; words[R_LAT] = 32'h0c11; words[R_INT_ENABLE] = 32'h6;
    foreach (words[offset]) begin
      raw_access(1'b1, offset, words[offset], 4'hf, refused, value, 0);
      raw_access(1'b0, offset, 0, 4'hf, refused, value, 0);
      if (refused || value !== words[offset]) `uvm_error("REG_NEXT", $sformatf("the access after the write of %h to %h reads %h", words[offset], offset, value))
      else same++;
      raw_access(1'b1, offset, after_reset(offset), 4'hf, refused, value, 0);
      raw_access(1'b0, offset, 0, 4'hf, refused, value, 0);
      if (refused || value !== after_reset(offset)) `uvm_error("REG_NEXT", $sformatf("the access after the write of %h to %h reads %h", after_reset(offset), offset, value))
    end
    goals.hit("each setting was read in the access after its write", same == words.num());
  endtask

  protected task step_debt();
    limits_t l = device_limits(1600), slow = l;
    bit      before_, after_;
    slow.trfc = 1023;                                  // 256 cycles, more than one interval
    write_limits(slow);
    tick = settings.trefi;
    expect_write(R_CTRL, 32'h1, 1'b0, "the enable");
    clk_rst.wait_cycles(1);
    for (int n = 1; n <= 14; n++) begin
      bit        refused;
      bit [31:0] value;
      int        edge_ = enabled_at + 1 + n * tick;    // the first cycle after the interval n
      clk_rst.wait_cycles(edge_ - 12 - n % 2 - cycle);
      repeat (12) raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, 0);
    end
    clk_rst.wait_cycles(8);
    judge_debts(tick, cycle, before_, after_);
    goals.hit("the debt was read in the cycle before and in the cycle after a change", before_ && after_);
    disable_block();
    write_limits(l);
  endtask

  // The access phase ends at the first edge with rst_n at 0
  protected task write_at_reset(bit [11:0] offset, bit [31:0] data, int edges);
    bit        refused;
    bit [31:0] value;
    expect_read(offset, offset == R_CTRL ? 32'h0 : env.scoreboard.register_value(offset), "before the write at a reset edge");
    fork
      raw_access(1'b1, offset, data, 4'hf, refused, value, 3);
      begin
        do @(cfg.probe.cb); while (!(cfg.probe.cb.now.psel && !cfg.probe.cb.now.penable));
        reset_block(edges);
      end
    join
    expect_reset_values($sformatf("after a write to %h that ended at a reset edge", offset));
  endtask
endclass

// ACC-01: the write of 1 to a W1C bit in each cycle from 3 before to 3 after the event that sets the bit. irq shows the first cycle
// with the bit at 1, so a round without a clear says in which cycle the block sets it.
class t_set_and_clear extends ddr_mc_step_test;
  protected int       steps[7] = '{-3, -2, -1, 0, 1, 2, 3};
  protected int       steps_done;                      // rounds with the distance that they were to have
  protected bit [2:0] kept;                            // bits that a write of 0 has met at 1

  `uvm_component_utils(t_set_and_clear)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    goals.need("AXI_ERR was set and cleared in one cycle, by a read and by a write"); goals.need("IDLE was set and cleared in one cycle"); goals.need("REF_LATE was set and cleared in one cycle");
    goals.need("the three bits were cleared in each cycle from 3 before to 3 after the event"); goals.need("a write of 0 met the three bits at 1");
    fork watch_cycles(); join_none
    start_dram();
    step_error(); step_idle(); step_late();
    goals.hit("the three bits were cleared in each cycle from 3 before to 3 after the event", steps_done == 28);
    goals.hit("a write of 0 met the three bits at 1", kept == 3'b111);
  endtask

  // `by`: the cycles from the one in which the block has set the bit to the write of 1
  protected task judge_bit(bit [2:0] mask, int by, string what);
    expect_read(R_INT_STATUS, by <= 0 ? 32'(mask) : 32'h0, $sformatf("%s, and a write of 1 %0d cycles after the one that sets the bit", what, by));
    if (by > 0) return;
    expect_write(R_INT_STATUS, 32'h0, 1'b0, "INT_STATUS");
    expect_read(R_INT_STATUS, 32'(mask), "after a write of 0 to a bit at 1");
    kept |= mask;
  endtask

  protected task step_error();
    bit [1:0] same;
    expect_write(R_INT_ENABLE, 32'h1, 1'b0, "INT_ENABLE");
    for (int write = 0; write < 2; write++) begin
      int        got, sets;
      bit [31:0] none;
      expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");
      step_access(one_error(random_error(1'(write), 2'($urandom_range(3, 2)))), 6, 1'b1, R_INT_STATUS, 32'h0, got, none);
      sets = irq_rose - 1 - taken[write];              // from the handshake to the cycle in which the block sets the bit
      expect_read(R_INT_STATUS, 32'h1, "a refused burst and a write of 0");
      steps.shuffle();
      foreach (steps[n]) begin
        got = 99;
        for (int tries = 0; tries < TRIES && got != sets + steps[n]; tries++) begin
          expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");
          step_access(one_error(random_error(1'(write), 2'($urandom_range(3, 2)))), sets + steps[n], 1'b1, R_INT_STATUS, 32'h1, got, none);
          clk_rst.wait_cycles(3);
          judge_bit(3'b001, got - sets, write ? "a refused write" : "a refused read");
        end
        if (got == sets + steps[n]) steps_done++;
        if (got == sets) same[write] = 1'b1;
      end
    end
    goals.hit("AXI_ERR was set and cleared in one cycle, by a read and by a write", same == '1);
  endtask

  // PRECHARGE of all banks, which are closed, with a wait that leaves room for the clears before its end
  protected task step_idle();
    int sets;
    bit same;
    disable_block();
    expect_write(R_INT_ENABLE, 32'h4, 1'b0, "INT_ENABLE");
    expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");
    access_after(4, R_SW_CMD, 32'd10 << 20 | 32'h4_0400);
    access_after(20, R_INT_STATUS, 32'h0);
    clk_rst.wait_cycles(1);
    sets = irq_rose - 1 - commanded;
    expect_read(R_INT_STATUS, 32'h4, "a command of software and a write of 0");
    steps.shuffle();
    foreach (steps[n]) begin
      int got;
      expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");
      access_after(4, R_SW_CMD, 32'd10 << 20 | 32'h4_0400);
      access_after(sets + steps[n] - 2, R_INT_STATUS, 32'h4);        // an access takes two cycles
      clk_rst.wait_cycles(1);
      got = accessed - commanded - sets;
      clk_rst.wait_cycles(8);
      judge_bit(3'b100, got, "the end of a command of software");
      if (got == steps[n]) steps_done++;
      if (got == 0) same = 1'b1;
    end
    goals.hit("IDLE was set and cleared in one cycle", same);
  endtask

  // A REFRESH takes 256 cycles here, and one or two intervals end in this time. So the debt grows to 9, each REFRESH takes it to 8, and the
  // next end of an interval sets the bit again (5.8#9). At most one interval is lost between two REFRESH commands. The block is disabled at the start
  protected task step_late();
    limits_t   l = device_limits(settings.speed), slow = l;
    int        interval = $urandom_range(170, 140), lead = 3;
    bit        same;
    bit [31:0] refresh_then = env.scoreboard.register_value(R_REFRESH);
    slow.trfc = 1023;
    write_limits(slow);
    expect_write(R_REFRESH, 32'h7_0000 | 32'(interval), 1'b0, "a short interval");
    expect_write(R_INT_ENABLE, 32'h2, 1'b0, "INT_ENABLE");
    expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");
    enable_block();
    clk_rst.wait_cycles(1);
    for (int n = 0; n < longest_wait && irq_rose < enabled_at; n++) clk_rst.wait_cycles(1);
    steps.shuffle();
    foreach (steps[n]) begin
      int got = 99;
      for (int tries = 0; tries < 4 * TRIES && got != steps[n]; tries++) begin
        int sent = command_at[ddr_pkg::REFRESH], sets;                // `sets`: the last cycle of the interval with the REFRESH
        expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");
        for (int w = 0; w < longest_wait && command_at[ddr_pkg::REFRESH] == sent; w++) clk_rst.wait_cycles(1);
        sent = command_at[ddr_pkg::REFRESH];
        sets = enabled_at + ((sent - enabled_at) / interval + 1) * interval;
        // A REFRESH is retired up to 3 cycles before it is at the pins (5.8#2), and that has to be in this interval, too
        if ((sent - enabled_at) % interval < 4 || sets - sent < 20) begin clk_rst.wait_cycles(interval); continue; end
        access_after(sets + steps[n] - cycle - lead, R_INT_STATUS, 32'h2);
        clk_rst.wait_cycles(1);
        got = accessed - sets;
        lead += got - steps[n];
        clk_rst.wait_cycles(4);
        judge_bit(3'b010, got, "the debt that becomes 9 again");
        if (irq_rose != sets + 1) `uvm_error("REF_LATE", $sformatf("irq rose in cycle %0d, and the interval ended in cycle %0d", irq_rose, sets))
      end
      if (got == steps[n]) steps_done++;
      if (got == 0) same = 1'b1;
    end
    goals.hit("REF_LATE was set and cleared in one cycle", same);
    disable_block();
    write_limits(l);
    expect_write(R_REFRESH, refresh_then, 1'b0, "the interval of before");
  endtask
endclass

// ACC-02: each writable register with other legal values in its fields, first with 1 and then with 0 in all reserved bits. The table
// has the bits of section 4.2 once more, written by hand.
class t_reserved_bits extends ddr_mc_field_test;
  protected bit [31:0] listed[bit [11:0]];             // the bits that section 4.2 lists
  protected bit [11:0] with_ones[$];                   // the registers that have taken a write with 1 in every reserved bit

  `uvm_component_utils(t_reserved_bits)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task steps();
    listed[R_CTRL] = 32'h1; listed[R_PINS] = 32'h3; listed[R_SW_CMD] = 32'hfff7_ffff; listed[R_SCHED] = 32'hff; listed[R_MAP] = 32'h33;
    listed[R_REFRESH] = 32'h0007_1fff; listed[R_TIM0] = 32'h0f3f_1f1f; listed[R_TIM1] = 32'h03ff_1f7f; listed[R_TIM2] = 32'h000f_3fff;
    listed[R_TIM3] = 32'h1fff; listed[R_LAT] = 32'h1f1f; listed[R_INT_STATUS] = 32'h7; listed[R_INT_ENABLE] = 32'h7; listed[R_ERR_INFO] = 32'hf313;
    listed[R_STAT_CLEAR] = 32'h1;
    goals.need("every writable register was written with 1 in its reserved bits");
    write_both(R_PINS, 32'h0, 32'h0);
    for (int round = 0; round < 3; round++)
      foreach (kept[offset]) begin
        bit [31:0] data = kept[offset];
        while (data == kept[offset]) foreach (fields[n]) if (fields[n].offset == offset) data = with_field(data, fields[n], $urandom_range(fields[n].last, fields[n].first));
        write_both(offset, data, data);
        kept[offset] = data;
      end
    reset_block();
    start_dram();
    write_both(R_CTRL, 32'h1, 32'h1);
    expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");                       // the commands of the start have set IDLE
    events();
    expect_write(R_CTRL, ~listed[R_CTRL], 1'b0, "the disable, with 1 in the reserved bits");
    expect_read(R_CTRL, 32'h0, "the disable");
    wait_idle();
    write_both(R_PINS, 32'h3, 32'h3);
    commands();
    goals.hit("every writable register was written with 1 in its reserved bits", with_ones.unique().size() == listed.num());
    resume_block();
  endtask

  // `wanted` is what the register reads after both writes
  protected task write_both(bit [11:0] offset, bit [31:0] fields_, bit [31:0] wanted);
    expect_write(offset, fields_ | ~listed[offset], 1'b0, "1 in the reserved bits");
    with_ones.push_back(offset);
    expect_read(offset, wanted, "after a write with 1 in the reserved bits");
    expect_write(offset, fields_, 1'b0, "0 in the reserved bits");
    expect_read(offset, wanted, "after a write with 0 in the reserved bits");
  endtask

  // The registers in which a write of 1 clears something. With 0 in the fields the reserved bits alone may change nothing, and the
  // bits of the log that only the block writes stay as they are, too.
  protected task events();
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    bit             refused;
    bit [31:0]      reads, info;
    void'(list.add(1'b1, 4, 32'h1000, 4)); void'(list.add(1'b0, 5, 32'h1000, 4)); void'(list.add(1'b1, 10, 32'h2000, 1, 2)); void'(list.add(1'b0, 6, 32'hc000_0000, 1));
    list.one_by_one = 1'b1;
    run_axi(list);
    wait_served();
    clk_rst.wait_cycles(4);
    info = 32'ha213;                                   // a write with the ID 10, SLVERR, and a second error after it
    write_both(R_INT_STATUS, 32'h0, 32'h1);
    write_both(R_ERR_INFO, 32'h0, info);
    expect_write(R_ERR_INFO, 32'h1 | ~listed[R_ERR_INFO] | 32'h5110, 1'b0, "VALID, the reserved bits and some that only the block writes");
    expect_read(R_ERR_INFO, info & ~32'h1, "the log after the clear of VALID");
    write_both(R_INT_STATUS, 32'h1, 32'h0);
    raw_access(1'b0, R_STAT_RD, 0, 4'hf, refused, reads);
    if (reads != 2) `uvm_error("REG_VALUE", $sformatf("STAT_RD is %0d after a read burst of two lines", reads))
    write_both(R_STAT_CLEAR, 32'h0, 32'h0);
    expect_read(R_STAT_RD, reads, "after writes to STAT_CLEAR with 0 in CLEAR");
    write_both(R_STAT_CLEAR, 32'h1, 32'h0);
    expect_read(R_STAT_RD, 32'h0, "after writes to STAT_CLEAR with 1 in CLEAR");
  endtask

  // SW_CMD has one reserved bit. The scoreboard compares the command at the PHY interface
  protected task commands();
    for (int n = 0; n < 2; n++) begin
      expect_write(R_SW_CMD, 32'd12 << 20 | 32'h4_0400 | (n == 0 ? ~listed[R_SW_CMD] : 32'h0), 1'b0, "SW_CMD");
      if (n == 0) with_ones.push_back(R_SW_CMD);
      wait_idle();
      expect_read(R_SW_CMD, 32'h0, "SW_CMD");
    end
  endtask
endclass

// ACC-03: a write with one illegal field, or at an illegal time, changes no field, and each other one changes them all. STATUS.BUSY falls
// around the access phase of a write: reads of STATUS say in which cycle it is 0 for the first time after a command of software.
class t_refused_settings extends ddr_mc_step_test;
  protected bit [31:0] kept[bit [11:0]], other[bit [11:0]];                      // what each setting has, and a legal word with other fields
  protected bit        partly, by_busy;

  `uvm_component_utils(t_refused_settings)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    goals.need("a refused write had another field with a legal new value"); goals.need("a write was refused only because of STATUS.BUSY");
    goals.need("STATUS.BUSY fell in the setup phase, in the access phase and in the cycle after it, for each setting");
    goals.need("a legal write was refused while the block is enabled, and while it ends its work");
    fork watch_cycles(); join_none
    for (int offset = R_SCHED; offset <= R_LAT; offset += 4) kept[12'(offset)] = after_reset(12'(offset));
    other[R_SCHED] = 32'h2f; other[R_MAP] = 32'h12; other[R_REFRESH] = 32'h3_0a00; other[R_TIM0] = 32'h0b2c_1512; other[R_TIM1] = 32'h0200_1330;
    other[R_TIM2] = 32'h0007_2877; other[R_TIM3] = 32'h0a73; other[R_LAT] = 32'h0b0c;
    fields_alone();
    foreach (kept[offset]) kept[offset] = after_reset(offset);
    reset_block();
    start_dram();
    // The driver may leave another word than the reset does
    foreach (kept[offset]) begin
      bit refused;
      raw_access(1'b0, offset, 0, 4'hf, refused, kept[offset]);
    end
    while_enabled();
    disable_block();
    falling_busy();
    foreach (kept[offset]) if (kept[offset] != after_reset(offset)) `uvm_error("TEST", $sformatf("the test leaves %h at %h", kept[offset], offset))
    goals.hit("a refused write had another field with a legal new value", partly);
    goals.hit("a write was refused only because of STATUS.BUSY", by_busy);
    resume_block();
  endtask

  // A write, and a read of all that the register has after it
  protected task attempt(bit [11:0] offset, bit [31:0] data, bit refused, string when_, input int idle = -1);
    bit        slverr;
    bit [31:0] value;
    raw_access(1'b1, offset, data, 4'hf, slverr, value, idle);
    if (slverr !== refused) `uvm_error("REG_REFUSED", $sformatf("%0s: PSLVERR is %b for the write of %h to %h", when_, slverr, data, offset))
    if (!refused) kept[offset] = data;
    expect_read(offset, kept[offset], when_);
  endtask

  // The block is disabled and idle, and the DRAM in reset. Each illegal word has new legal values in its other fields
  protected task fields_alone();
    for (int n = 0; n < 2; n++) begin
      attempt(R_TIM0, 32'h0a21_0310 + n, 1'b1, "TRP 3");
      attempt(R_TIM0, 32'h0a21_0410 + n, 1'b0, "TRP 4");
      attempt(R_TIM0, 32'h0b22_1f12 + n, 1'b0, "TRP 31");
      attempt(R_TIM0, 32'h0822_0303 + n, 1'b1, "TRP 3 again");
      attempt(R_LAT, 32'h0a08 + (n << 8), 1'b1, "CL 8");
      attempt(R_LAT, 32'h0a09 + (n << 8), 1'b0, "CL 9");
      attempt(R_LAT, 32'h0c18 + (n << 8), 1'b0, "CL 24");
      attempt(R_LAT, 32'h0e19 + (n << 8), 1'b1, "CL 25");
      attempt(R_MAP, 32'h03 | 32'(n) << 4, 1'b1, "MODE 3");
      attempt(R_MAP, 32'h00 | 32'(n) << 4, 1'b0, "MODE 0");
      attempt(R_MAP, 32'h23, 1'b1, "MODE 3 again");
    end
    partly = 1'b1;
  endtask

  protected task while_enabled();
    bit        refused, late;
    bit [31:0] value;
    foreach (other[offset]) attempt(offset, other[offset], 1'b1, "while CTRL.ENABLE is 1");
    // ENABLE decides from the access after its own write on
    disable_block();
    wait_idle();
    attempt(R_SCHED, other[R_SCHED], 1'b0, "after the disable");
    attempt(R_SCHED, after_reset(R_SCHED), 1'b0, "after the disable");
    raw_access(1'b1, R_CTRL, 32'h1, 4'hf, refused, value, 0);
    attempt(R_SCHED, other[R_SCHED], 1'b1, "in the access after the enable", 0);
    // While the block ends its work: a write burst whose last beat comes late keeps STATUS.BUSY at 1
    begin
      ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
      one.add(1'b1, 3, 32'h4000, 2).data_wait = 120;
      fork
        run_axi(one);
        begin
          clk_rst.wait_cycles(12);
          expect_write(R_CTRL, 32'h0, 1'b0, "the disable");
          foreach (other[offset]) attempt(offset, other[offset], 1'b1, "while the block ends its work", 0);
          late = missing_data() == 1;
        end
      join
    end
    wait_idle();
    goals.hit("a legal write was refused while the block is enabled, and while it ends its work", late);
    by_busy = late;
    raw_access(1'b1, R_CTRL, 32'h1, 4'hf, refused, value, 0);
  endtask

  protected function int missing_data();
    return env.scoreboard.missing_data();
  endfunction

  protected task command();
    access_after(3, R_SW_CMD, 32'd8 << 20 | 32'h4_0400);
  endtask

  // `falls` is the first cycle with STATUS.BUSY at 0, counted from the end of the write to SW_CMD
  protected task falling_busy();
    int falls = -1, seen_busy = -1, all = 0;
    for (int at = 4; at <= 20; at++) begin
      bit        refused;
      bit [31:0] value;
      command();
      raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, at - 2);
      clk_rst.wait_cycles(1);
      if (accessed - commanded != at) `uvm_error("STEP", $sformatf("a read %0d cycles after the command, and not %0d", accessed - commanded, at))
      if (value[0]) seen_busy = at; else if (falls < 0) falls = at;
      wait_idle();
    end
    if (falls != seen_busy + 1) `uvm_error("BUSY_EDGE", $sformatf("STATUS.BUSY is 1 in cycle %0d and 0 in cycle %0d after the command", seen_busy, falls))
    foreach (other[offset])
      for (int by = -1; by <= 1; by++) begin           // -1: STATUS.BUSY is still 1 in the access phase
        command();
        attempt(offset, other[offset], by < 0, by < 0 ? "STATUS.BUSY falls after the access phase" : by == 0 ? "STATUS.BUSY falls in the access phase" : "STATUS.BUSY falls in the setup phase", falls + by - 2);
        all++;
        wait_idle();
        attempt(offset, after_reset(offset), 1'b0, "the block is idle");
      end
    goals.hit("STATUS.BUSY fell in the setup phase, in the access phase and in the cycle after it, for each setting", falls == seen_busy + 1 && all == 24);
  endtask
endclass

// ACC-04: refused accesses, and what they must not do. Before them the counters, the settings and the log have other values than 0.
class t_no_action extends ddr_mc_step_test;
  protected bit [31:0] was[bit [11:0]];
  protected int        sent, refused_commands;         // the commands at the PHY interface, and the refused writes to SW_CMD
  protected bit [3:0]  reasons;                        // SW_CMD: PSTRB, ENABLE, a command of software, the end of the work

  `uvm_component_utils(t_no_action)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = 3000;                             // no refresh of the block during the parts below
  endfunction

  protected virtual function void look(ddr_mc_ports_t p);
    if (p.phy_cs_n !== 4'hf) sent += $countones(~p.phy_cs_n);
  endfunction

  virtual task body();
    bit [11:0] none[7] = '{12'h001, 12'h002, 12'h034, 12'h03c, 12'h068, 12'h0fc, 12'hffc};
    goals.need("a write to SW_CMD was refused for its strobes, for ENABLE, for a command under way and for the end of the work");
    goals.need("a write of 1 to STAT_CLEAR was refused for each value of its strobes"); goals.need("the counters of commands were other than 0");
    fork watch_cycles(); join_none
    start_dram();
    fill();
    disable_block();
    env_refresh();
    remember();
    foreach (none[n]) begin
      expect_refused(1'b0, none[n], 0, 4'hf); expect_refused(1'b1, none[n], $urandom, 4'hf); expect_refused(1'b1, none[n], '1, 4'hf);
    end
    // While the block is disabled and idle, PSTRB is the only reason. OP is REFRESH, which would show at the pins and in STAT_REF
    for (int strb = 0; strb < 15; strb++) begin
      expect_refused(1'b1, R_SW_CMD, 32'h2_0000, 4'(strb));
      expect_refused(1'b1, R_STAT_CLEAR, 32'h1, 4'(strb));
      expect_refused(1'b1, R_CTRL, 32'h1, 4'(strb));
    end
    reasons[0] = 1'b1;
    compare("while the block is disabled", 0);
    goals.hit("a write of 1 to STAT_CLEAR was refused for each value of its strobes");
    under_way();
    enable_block();
    remember();
    for (int strb = 0; strb < 15; strb++) expect_refused(1'b1, R_CTRL, 32'h0, 4'(strb));
    expect_refused(1'b1, R_SW_CMD, 32'h2_0000, 4'hf); expect_refused(1'b1, R_SW_CMD, 32'h0010_0000, 4'hf); expect_refused(1'b1, R_SW_CMD, 32'h2_0000, 4'h7);
    reasons[1] = 1'b1;
    compare("while the block is enabled", 0);
    at_the_end();
    goals.hit("a write to SW_CMD was refused for its strobes, for ENABLE, for a command under way and for the end of the work", reasons == '1);
  endtask

  protected task expect_refused(bit write, bit [11:0] offset, bit [31:0] data, bit [3:0] strb);
    bit        refused;
    bit [31:0] value;
    raw_access(write, offset, data, strb, refused, value);
    if (!refused || !write && value != 0)
      `uvm_error("REG_REFUSED", $sformatf("PSLVERR is %b for the %0s %h, data %h, PSTRB %b, and the read gives %h", refused, write ? "write to" : "read of", offset, data, strb, value))
  endtask

  // Every register that a read can show
  protected task remember();
    bit refused;
    clk_rst.wait_cycles(6);
    for (int offset = 0; offset <= 'h60; offset += 4) if (is_register(12'(offset))) raw_access(1'b0, 12'(offset), 0, 4'hf, refused, was[12'(offset)]);
    for (int offset = R_STAT_RD; offset <= R_STAT_CYCLES; offset += 4) if (was[12'(offset)] == 0) `uvm_error("TEST", $sformatf("the counter at %h is 0 before the refused accesses", offset))
    goals.hit("the counters of commands were other than 0");
    sent = 0;
  endtask

  protected task compare(string when_, int commands);
    clk_rst.wait_cycles(6);
    if (sent != commands) `uvm_error("ACTION", $sformatf("%0s: %0d commands at the PHY interface and not %0d", when_, sent, commands))
    foreach (was[offset]) expect_read(offset, was[offset], when_);
  endtask

  // A READ, WRITE, ACTIVATE, some cycles with BUSY, two errors in the log, and settings of their own
  protected task fill();
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    void'(list.add(1'b1, 1, 32'h3000, 8)); void'(list.add(1'b0, 2, 32'h3000, 8));
    add_error(list, random_error(1'b1, SLVERR)); add_error(list, random_error(1'b0, DECERR));
    list.one_by_one = 1'b1;
    run_axi(list);
    expect_write(R_INT_ENABLE, 32'h5, 1'b0, "INT_ENABLE");
  endtask

  // One REFRESH of software, so that STAT_REF is not 0
  protected task env_refresh();
    int error;
    env.sw.refresh(settings.speed, 1, error);
    if (error != 0) `uvm_error("SW_REFRESH", $sformatf("the C driver ended with the error %h", error))
    wait_idle();
  endtask

  // A command of software is under way. STAT_CYCLES counts on, so it is not compared, and the command itself is the only one
  protected task under_way();
    bit [31:0] busy;
    bit        refused;
    remember();
    expect_write(R_SW_CMD, 32'd400 << 20 | 32'h4_0400, 1'b0, "SW_CMD");
    expect_refused(1'b1, R_SW_CMD, 32'h2_0000, 4'hf); expect_refused(1'b1, R_SW_CMD, 32'h0050_0400, 4'hf); expect_refused(1'b1, R_SW_CMD, 32'h2_0000, 4'he);
    expect_refused(1'b1, R_CTRL, 32'h1, 4'hf); expect_refused(1'b1, R_PINS, 32'h0, 4'hf); expect_refused(1'b1, R_STAT_CLEAR, 32'h1, 4'h1);
    raw_access(1'b0, R_STATUS, 0, 4'hf, refused, busy);
    if (!busy[0]) `uvm_error("TEST", "the command of software has ended before the refused writes");
    reasons[2] = busy[0];
    wait_idle();
    was.delete(R_STAT_CYCLES);
    was[R_INT_STATUS] |= 32'h4;
    compare("while a command of software was under way", 1);
  endtask

  // CTRL.ENABLE is 0, and the block still waits for the data of a write
  protected task at_the_end();
    ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
    int             refreshes_before = refreshes();
    one.add(1'b1, 3, 32'h3000, 2).data_wait = 100;
    fork
      run_axi(one);
      begin
        clk_rst.wait_cycles(10);
        expect_write(R_CTRL, 32'h0, 1'b0, "the disable");
        expect_refused(1'b1, R_SW_CMD, 32'h2_0000, 4'hf); expect_refused(1'b1, R_CTRL, 32'h1, 4'hf);
        reasons[3] = env.scoreboard.missing_data() == 1;
      end
    join
    wait_idle();
    if (refreshes() != refreshes_before) `uvm_error("ACTION", "a REFRESH came after a refused write to SW_CMD")
    expect_read(R_CTRL, 32'h0, "after a refused enable");
    clk_rst.wait_cycles(4);
    resume_block();
  endtask
endclass

// LOG-02 and LOG-03: errors while the log is full, and the log after VALID is cleared
class t_log_kept extends ddr_mc_step_test;
  `uvm_component_utils(t_log_kept)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    int kinds[4] = '{0, 1, 2, 3};
    int first_cycle = 0, lost = 0, replaced = 0;
    goals.need("OVERFLOW was read in the first cycle after the second error, which had other values in every field");
    goals.need("VALID alone was cleared with OVERFLOW at 1, and the next error had other values in every field");
    fork watch_cycles(); join_none
    start_dram();
    kinds.shuffle();
    foreach (kinds[n]) begin
      error_t a, b, c;
      int     got = 99;
      // The second error, with the read of ERR_INFO in the cycle after its address
      for (int tries = 0; tries < TRIES && got != 1; tries++) begin
        bit [31:0] info;
        a = random_error(kinds[n][0], kinds[n][1] ? DECERR : SLVERR); b = other_error(a);
        expect_write(R_ERR_INFO, 32'h3, 1'b0, "ERR_INFO");
        cause(a);
        expect_log(a, 1'b0, 1'b1, "after the first error");
        step_access(one_error(b), 1, 1'b0, R_ERR_INFO, 0, got, info);
        if (info[1:0] != {got > 0, 1'b1}) `uvm_error("LOG_CYCLE", $sformatf("%0d cycles after the address of a second error ERR_INFO is %h", got, info))
        expect_log(a, 1'b1, 1'b1, "after the second error");
      end
      if (got == 1) first_cycle++;
      c = random_error($urandom_range(1), 2'($urandom_range(3, 2))); c.id = a.id + 4'($urandom_range(15, 1)); c.addr[29:0] = ~a.addr[29:0] ^ 30'h40;
      cause(c);
      expect_log(a, 1'b1, 1'b1, "after the third error");
      expect_write(R_ERR_INFO, 32'h2, 1'b0, "the clear of OVERFLOW alone");
      expect_log(a, 1'b0, 1'b1, "after the clear of OVERFLOW alone");
      cause(other_error(a));
      expect_log(a, 1'b1, 1'b1, "after the fourth error");
      lost++;

      // LOG-03, first with OVERFLOW at 0
      expect_write(R_ERR_INFO, 32'h2, 1'b0, "the clear of OVERFLOW");
      for (int overflow = 0; overflow < 2; overflow++) begin
        expect_write(R_ERR_INFO, 32'h1, 1'b0, "the clear of VALID alone");
        expect_log(a, 1'(overflow), 1'b0, "after the clear of VALID alone");
        clk_rst.wait_cycles(100);
        expect_log(a, 1'(overflow), 1'b0, "100 cycles after the clear of VALID alone");
        b = other_error(a);
        cause(b);
        expect_log(b, 1'(overflow), 1'b1, "after the error that finds VALID at 0");
        if (overflow) begin
          replaced++;
          expect_write(R_ERR_INFO, 32'h2, 1'b0, "the clear of OVERFLOW");
          expect_log(b, 1'b0, 1'b1, "after the clear of OVERFLOW");
        end else begin
          cause(a);
          expect_log(b, 1'b1, 1'b1, "after an error that finds VALID at 1");
        end
        a = b;
      end
    end
    goals.hit("OVERFLOW was read in the first cycle after the second error, which had other values in every field", first_cycle == 4 && lost == 4);
    goals.hit("VALID alone was cleared with OVERFLOW at 1, and the next error had other values in every field", replaced == 4);
  endtask
endclass

// LOG-04 and LOG-05: the clear of VALID in each cycle from 2 before to 2 after an address handshake, and a refused read and a
// refused write in one cycle
class t_log_same_cycle extends ddr_mc_step_test;
  `uvm_component_utils(t_log_same_cycle)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    int       steps[5] = '{-2, -1, 0, 1, 2};
    int       seen = 0;
    bit [2:0] same;
    bit [1:0] both;
    goals.need("VALID was cleared in the cycle of a refused read, of a refused write and of both");
    goals.need("VALID was cleared in each cycle from 2 before to 2 after the address, for all three");
    goals.need("a read and a write were refused in one cycle, with VALID at 0 and at 1");
    fork watch_cycles(); join_none
    start_dram();
    for (int kind = 0; kind < 3; kind++) begin         // a read, a write, both
      steps.shuffle();
      foreach (steps[n]) begin
        int got = 99;
        for (int tries = 0; tries < TRIES && got != steps[n]; tries++) begin
          error_t old, now;
          bit     together;
          old = random_error($urandom_range(1), 2'($urandom_range(3, 2)));
          round(kind, steps[n], 1'b1, 1'b1, old, now, got, together);
          if (!together) begin got = 99; continue; end
          // Until the cycle of the address the clear makes room, and the error of the read goes first. After it the error finds the
          // log full, and then VALID goes to 0.
          if (got <= 0) expect_log(now, 1'(kind == 2), 1'b1, $sformatf("a clear of VALID %0d cycles after the address, kind %0d", got, kind));
          else expect_log(old, 1'b1, 1'b0, $sformatf("a clear of VALID %0d cycles after the address, kind %0d", got, kind));
        end
        if (got == steps[n]) seen++;
        if (got == 0) same[kind] = 1'b1;
      end
    end
    for (int n = 0; n < 8; n++) begin
      error_t old, now;
      bit     together, full = 1'(n % 2);
      int     got;
      old = random_error(1'(n / 2 % 2), n / 4 % 2 ? DECERR : SLVERR);
      round(2, 4, full, 1'b0, old, now, got, together);
      if (!together) continue;
      expect_log(full ? old : now, 1'b1, 1'b1, full ? "both in one cycle with VALID at 1" : "both in one cycle with VALID at 0");
      both[full] = 1'b1;
    end
    goals.hit("VALID was cleared in the cycle of a refused read, of a refused write and of both", same == '1);
    goals.hit("VALID was cleared in each cycle from 2 before to 2 after the address, for all three", seen == 15);
    goals.hit("a read and a write were refused in one cycle, with VALID at 0 and at 1", both == '1);
  endtask

  // The log has the error `old`, with VALID as `full` says. Then the errors of `kind` come, and an access that clears VALID or, without
  // `clear`, reads STATUS. `now` is the error that has to be logged when there is room, and `together` says that both came in one cycle.
  protected task round(int kind, int distance, bit full, bit clear, error_t old, output error_t now, output int got, output bit together);
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    error_t         last;
    bit [31:0]      none;
    expect_write(R_ERR_INFO, 32'h3, 1'b0, "ERR_INFO");
    cause(old);
    if (!full) expect_write(R_ERR_INFO, 32'h1, 1'b0, "ERR_INFO");
    expect_log(old, 1'b0, full, "before the step");
    now = other_error(old);
    if (kind == 2) now.write = 1'b0; else now.write = 1'(kind);
    add_error(list, now);
    if (kind == 2) begin
      last = other_error(now); last.write = 1'b1;
      if ($urandom_range(1)) last.resp = now.resp;
      last.addr[31:30] = last.resp == DECERR ? 2'd2 : 2'd0;
      add_error(list, last);
    end
    step_access(list, distance, clear, clear ? R_ERR_INFO : R_STATUS, 32'h1, got, none);
    together = kind != 2 || taken[0] == taken[1];
  endtask
endclass

// INT-03 and EN-02: STATUS.BUSY falls while the block is enabled, and the bit IDLE stays 0. A disable without work sets it once. An enable
// leaves INT_STATUS, the error log and the counters as they are.
class t_idle_and_enable extends ddr_mc_step_test;
  `uvm_component_utils(t_idle_and_enable)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = 700;                              // a REFRESH for STAT_REF comes soon
  endfunction

  virtual task body();
    goals.need("STATUS.BUSY fell ten times while CTRL.ENABLE was 1"); goals.need("a disable of the idle block set IDLE once");
    goals.need("INT_STATUS with two bits, the log with OVERFLOW and all counters were other than 0 at an enable");
    fork watch_cycles(); join_none
    start_dram();
    while_enabled();
    for (int n = 0; n < 3; n++) keep_reports(n);
  endtask

  protected task while_enabled();
    int        falls = 0, rises;
    bit        refused;
    bit [31:0] value;
    expect_write(R_INT_ENABLE, 32'h4, 1'b0, "INT_ENABLE");
    expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS");                       // the commands of the start have set IDLE
    clk_rst.wait_cycles(2);
    rises = irq_rises;
    for (int n = 0; n < 10; n++) begin
      ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
      bit             was_busy = 1'b0;
      void'(one.add(1'(n % 2 == 0), n, 32'h5000 + 32'h400 * (n / 2), 12));
      fork
        run_axi(one);
        repeat (300) begin
          raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, 0);
          if (value[0]) was_busy = 1'b1; else if (was_busy) begin falls++; break; end
        end
      join
      clk_rst.wait_cycles(4);
      expect_read(R_INT_STATUS, 32'h0, "STATUS.BUSY fell while CTRL.ENABLE is 1");
    end
    goals.hit("STATUS.BUSY fell ten times while CTRL.ENABLE was 1", falls == 10);
    if (irq_rises != rises) `uvm_error("IDLE_ENABLED", "irq rose for IDLE while CTRL.ENABLE is 1")
    wait_idle();
    expect_write(R_CTRL, 32'h0, 1'b0, "the disable");
    clk_rst.wait_cycles(20);
    wait_idle();
    expect_read(R_INT_STATUS, 32'h4, "after a disable without work");
    if (irq_rises != rises + 1) `uvm_error("IDLE_ONCE", $sformatf("irq rose %0d times after a disable", irq_rises - rises))
    expect_write(R_INT_STATUS, 32'h4, 1'b0, "the clear of IDLE");
    clk_rst.wait_cycles(300);
    expect_read(R_INT_STATUS, 32'h0, "some time after the clear of IDLE");
    goals.hit("a disable of the idle block set IDLE once", irq_rises == rises + 1);
    expect_write(R_INT_ENABLE, 32'h0, 1'b0, "INT_ENABLE");
    resume_block();
  endtask

  // Two errors and some traffic, then a disable. All that the block has reported by then is still there after the enable
  protected task keep_reports(int n);
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    error_t         e = random_error(1'(n), n / 2 % 2 ? DECERR : SLVERR);
    bit [31:0]      was[bit [11:0]];
    bit             refused, all = 1'b1;
    int             before_ = refreshes();
    e.id |= 4'h1; e.addr |= 32'h8;
    expect_write(R_INT_STATUS, 32'h7, 1'b0, "INT_STATUS"); expect_write(R_ERR_INFO, 32'h3, 1'b0, "ERR_INFO"); expect_write(R_STAT_CLEAR, 32'h1, 1'b0, "STAT_CLEAR");
    void'(list.add(1'b1, 1, 32'h9000, 6)); void'(list.add(1'b0, 2, 32'h9000, 6));
    add_error(list, e); add_error(list, other_error(e));
    list.one_by_one = 1'b1;
    run_axi(list);
    while (refreshes() < before_ + 2) clk_rst.wait_cycles(1);                      // one may have come before the clear
    disable_block();
    clk_rst.wait_cycles(20);
    for (int offset = R_INT_STATUS; offset <= R_STAT_CYCLES; offset += 4) if (offset != R_INT_ENABLE) begin
      raw_access(1'b0, 12'(offset), 0, 4'hf, refused, was[12'(offset)]);
      if (was[12'(offset)] == 0) begin all = 1'b0; `uvm_error("TEST", $sformatf("the register at %h is 0 before the enable", offset)) end
    end
    if (was[R_INT_STATUS] != 32'h5) `uvm_error("REG_VALUE", $sformatf("INT_STATUS is %h after two errors and a disable", was[R_INT_STATUS]))
    expect_log(e, 1'b1, 1'b1, "before the enable");
    enable_block();
    foreach (was[offset]) expect_read(offset, was[offset], "after the enable");
    goals.hit("INT_STATUS with two bits, the log with OVERFLOW and all counters were other than 0 at an enable", all);
  endtask
endclass

// STAT-04: a write of 1 to STAT_CLEAR in each cycle around the count of a READ, a WRITE, an ACTIVATE and a REFRESH of the block. Section 5.10
// leaves open for 3 cycles when the block counts a command, so reads of the counter first show the cycle in which it has the new value. The
// block adds the 1 at the edge before this cycle. A clear that ends at this edge comes in the cycle of the count.
class t_count_and_clear extends ddr_mc_step_test;
  protected ddr_pkg::command_e kinds[4] = '{ddr_pkg::READ, ddr_pkg::WRITE, ddr_pkg::ACTIVATE, ddr_pkg::REFRESH};
  protected int                sent[4];                // the commands so far, of the start too
  protected int                lead[4] = '{LATER, LATER, LATER, 0};
  protected int                row;

  `uvm_component_utils(t_count_and_clear)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = 260;
  endfunction

  protected virtual function void look(ddr_mc_ports_t p);
    if (p.phy_cs_n !== 4'hf) for (int phase = 0; phase < 4; phase++) foreach (kinds[k]) if (command_in(p, phase).kind == kinds[k]) sent[k]++;
  endfunction

  virtual task body();
    int        order[4] = '{0, 1, 2, 3};
    bit [3:0]  same, stepped, zero;
    bit [31:0] none;
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    goals.need("STAT_CLEAR took effect in the cycle of a count, for a READ, a WRITE, an ACTIVATE and a REFRESH");
    goals.need("STAT_CLEAR took effect in each cycle from 3 before to 3 after a count, for all four"); goals.need("a write of 0 to STAT_CLEAR met a count of each command");
    goals.need("STAT_CLEAR took effect in cycles that STAT_CYCLES counts"); goals.need("all five counters were other than 0 before a clear");
    fork watch_cycles(); join_none
    start_dram();
    for (int r = 0; r < 32; r++) void'(fill.add(1'b1, r % 16, 32'h4_0000 * r, 2));                     // a read needs bytes that are known
    run_axi(fill);
    order.shuffle();
    foreach (order[n]) begin
      int k = order[n], shown;
      int steps[7] = '{-3, -2, -1, 0, 1, 2, 3}, done = 0;
      first_shown(k, shown);
      steps.shuffle();
      foreach (steps[s]) begin
        int got = 99, before_, after_;
        // `by`: the cycles from the one with the count to the clear
        for (int tries = 0; tries < 2 * TRIES && got != steps[s]; tries++) begin
          round(k, shown - 1 + steps[s], 1'b1, R_STAT_CLEAR, 32'h1, got, before_, after_, none);
          if (got == 99) continue;
          got -= shown - 1;
          if (after_ != (got < 0 ? 1 : 0))
            `uvm_error("COUNT_CLEAR", $sformatf("the counter of %0s is %0d after a clear %0d cycles after the count of one command", kinds[k].name(), after_, got))
        end
        if (got == steps[s]) done++;
        if (got == 0) same[k] = 1'b1;
      end
      stepped[k] = done == 7;
      for (int tries = 0; tries < 2 * TRIES && !zero[k]; tries++) begin
        int got, before_, after_;
        round(k, shown - 1, 1'b1, R_STAT_CLEAR, 32'h0, got, before_, after_, none);
        if (got == 99) continue;
        if (after_ != before_ + 1) `uvm_error("COUNT_CLEAR", $sformatf("the counter of %0s is %0d after a write of 0 to STAT_CLEAR and one command, and it was %0d", kinds[k].name(), after_, before_))
        zero[k] = got == shown - 1;
      end
    end
    goals.hit("STAT_CLEAR took effect in the cycle of a count, for a READ, a WRITE, an ACTIVATE and a REFRESH", same == '1);
    goals.hit("STAT_CLEAR took effect in each cycle from 3 before to 3 after a count, for all four", stepped == '1);
    goals.hit("a write of 0 to STAT_CLEAR met a count of each command", zero == '1);
    all_five();
    disable_block();
    busy_cycles();
    resume_block();
  endtask

  protected task counter(int k, output int value);
    bit        refused;
    bit [31:0] data;
    raw_access(1'b0, k < 3 ? R_STAT_RD + 12'(4 * k) : 12'(R_STAT_REF), 0, 4'hf, refused, data);
    value = int'(data);
  endtask

  // One command of the kind k, with an access that ends `distance` cycles after the cycle of the command. `got` is the distance that came,
  // or 99 when a refresh or another command came between. The counter is read before and after.
  protected task round(int k, int distance, bit write, bit [11:0] offset, bit [31:0] data, output int got, output int before_, output int after_, output bit [31:0] value);
    bit refused;
    int earlier, accessed_;
    if (k < 3) begin
      ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
      counter(k, before_);
      earlier = sent[k];
      row = (row + 1) % 32;                            // each time another row of the bank, so each burst has an ACTIVATE
      one.add(1'(k == 1), 1, 32'h4_0000 * row, 1).address_wait = LATER;
      fork
        run_axi(one);
        begin
          raw_access(write, offset, data, 4'hf, refused, value, lead[k] + distance < 0 ? 0 : lead[k] + distance);
          clk_rst.wait_cycles(1);
          accessed_ = accessed;
        end
      join
      wait_served();
      clk_rst.wait_cycles(6);
    end else begin
      // The idle block sends a REFRESH at the end of each interval, so the next one comes a whole interval after the last
      int next_;
      wait (command_at.exists(ddr_pkg::REFRESH));
      next_ = command_at[ddr_pkg::REFRESH] + settings.trefi;
      while (next_ < cycle + 30) next_ += settings.trefi;
      clk_rst.wait_cycles(next_ - cycle - 20);
      counter(k, before_);
      earlier = sent[k];
      clk_rst.wait_cycles(1);
      raw_access(write, offset, data, 4'hf, refused, value, next_ + distance - cycle - 2 + lead[k]);
      clk_rst.wait_cycles(1);
      accessed_ = accessed;
      clk_rst.wait_cycles(10);
    end
    got = accessed_ - command_at[kinds[k]];
    if (sent[k] != earlier + 1 || got > 60 || got < -60) got = 99;
    else begin
      lead[k] += distance - got;
      if (k < 3 && (lead[k] < 4 || lead[k] > 60)) lead[k] = LATER;
    end
    counter(k, after_);
  endtask

  // The first cycle with the new value of the counter, from the cycle of the command
  protected task first_shown(int k, output int shown);
    int steps[9] = '{-4, -3, -2, -1, 0, 1, 2, 3, 4}, newest_old = -99;
    shown = 99;
    steps.shuffle();
    foreach (steps[s]) begin
      int        got = 99, before_, after_;
      bit [31:0] value;
      for (int tries = 0; tries < 2 * TRIES && got != steps[s]; tries++) begin
        round(k, steps[s], 1'b0, k < 3 ? R_STAT_RD + 12'(4 * k) : 12'(R_STAT_REF), 0, got, before_, after_, value);
        if (got == 99) continue;
        if (after_ != before_ + 1 || !(int'(value) inside {before_, after_})) `uvm_error("COUNT", $sformatf("the counter of %0s goes from %0d over %0d to %0d with one command", kinds[k].name(), before_, value, after_))
        if (int'(value) == after_) begin if (got < shown) shown = got; end
        else if (got > newest_old) newest_old = got;
      end
    end
    if (shown != newest_old + 1 || shown < -3 || shown > 3)
      `uvm_error("COUNT_CYCLE", $sformatf("the counter of %0s has its old value until %0d cycles after the command, and the new one from %0d on", kinds[k].name(), newest_old, shown))
    `uvm_info("COUNT_CYCLE", $sformatf("the counter of %0s has the new value %0d cycles after the command", kinds[k].name(), shown), UVM_LOW)
  endtask

  // The clear of all counters together, in a cycle without a count
  protected task all_five();
    bit        refused, any_zero = 1'b0;
    bit [31:0] value;
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    int             refreshes_before = refreshes();
    void'(list.add(1'b1, 1, 32'h7000, 4)); void'(list.add(1'b0, 1, 32'h7000, 4));
    list.one_by_one = 1'b1;
    run_axi(list);
    while (refreshes() == refreshes_before) clk_rst.wait_cycles(1);                // and the next one is far away
    wait_served();
    clk_rst.wait_cycles(8);
    for (int offset = R_STAT_RD; offset <= R_STAT_CYCLES; offset += 4) begin raw_access(1'b0, 12'(offset), 0, 4'hf, refused, value); any_zero |= value == 0; end
    goals.hit("all five counters were other than 0 before a clear", !any_zero);
    expect_write(R_STAT_CLEAR, 32'h1, 1'b0, "STAT_CLEAR");
    for (int offset = R_STAT_RD; offset <= R_STAT_CYCLES; offset += 4) expect_read(12'(offset), 32'h0, "after the clear");
  endtask

  // STAT_CYCLES during a command of software. STATUS.BUSY is 1 from the first cycle after its write on (5.2#4), so a clear n cycles after
  // this write leaves the cycles after the clear, and the total of a command without a clear says how many they are.
  protected task busy_cycles();
    bit [31:0] whole, rest;
    bit        refused, met = 1'b1;
    for (int n = 1; n <= 6; n++) begin
      expect_write(R_STAT_CLEAR, 32'h1, 1'b0, "STAT_CLEAR");
      access_after(2, R_SW_CMD, 32'd16 << 20 | 32'h4_0400);
      if (n > 1) access_after(n - 2, R_STAT_CLEAR, 32'h1);
      clk_rst.wait_cycles(1);
      if (n > 1) met &= accessed - commanded == n;
      clk_rst.wait_cycles(30);
      raw_access(1'b0, R_STAT_CYCLES, 0, 4'hf, refused, rest);
      if (n == 1) whole = rest;
      else if (rest != whole - n) `uvm_error("COUNT_CLEAR", $sformatf("STAT_CYCLES is %0d after a clear in the cycle %0d of a command that takes %0d", rest, n, whole))
    end
    goals.hit("STAT_CLEAR took effect in cycles that STAT_CYCLES counts", met);
  endtask
endclass
