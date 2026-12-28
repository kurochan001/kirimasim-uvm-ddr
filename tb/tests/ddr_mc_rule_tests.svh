// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Directed tests of the registers, the reset, the interrupts and the refused bursts (chapters 3, 4 and 6 and section 5.9). The
// random tests reach most of this, too. These go through the tables of the specification row by row, with tables of their own.

// What they share: one access whose result is known
virtual class ddr_mc_directed_test extends ddr_mc_base_test;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    cfg.apb.err_mode = APB_ERR_TO_SEQ;
  endfunction

  protected task expect_read(bit [11:0] offset, bit [31:0] wanted, string when_);
    bit        refused;
    bit [31:0] value;
    raw_access(1'b0, offset, 0, 4'hf, refused, value);
    if (refused || value !== wanted) `uvm_error("REG_VALUE", $sformatf("%0s: the register at %h is %h and not %h, PSLVERR %b", when_, offset, value, wanted, refused))
  endtask

  protected task expect_write(bit [11:0] offset, bit [31:0] data, bit wanted, string when_, input bit [3:0] strb = 4'hf);
    bit        refused;
    bit [31:0] value;
    raw_access(1'b1, offset, data, strb, refused, value);
    if (refused !== wanted) `uvm_error("REG_REFUSED", $sformatf("%0s: PSLVERR is %b and not %b for the write of %h with PSTRB %b to %h", when_, refused, wanted, data, strb, offset))
  endtask

  // REG-ACCESS. A W1C transition needs three accepted accesses to the same register, with the bit read high before the
  // write and low afterwards. An intervening clear cannot borrow the earlier observation.
  protected bit [2:0] cleared;

  protected task watch_clears(bit [11:0] offset);
    bit [2:0] high, pending;
    forever begin
      ddr_mc_ports_t s;
      @(cfg.probe.cb);
      s = cfg.probe.cb.now;
      if (!s.rst_n) begin high = 0; pending = 0; continue; end
      if (!(s.psel && s.penable && s.pready && !s.pslverr && s.paddr == offset)) continue;
      if (s.pwrite) begin
        pending = (pending & ~s.pwdata[2:0]) | (high & s.pwdata[2:0]);
        high &= ~s.pwdata[2:0];
      end else begin
        cleared |= pending & ~s.prdata[2:0];
        high = s.prdata[2:0]; pending = 0;
      end
    end
  endtask

  // The column Reset of section 4.2
  protected function bit [31:0] after_reset(bit [11:0] offset);
    case (offset)
      12'h000: return 32'hdd40_0100;
      12'h014: return 32'h10;
      12'h018: return 32'h21;
      12'h01c: return 32'h0007_0618;
      12'h020: return 32'h061c_0b0b;
      12'h024: return 32'h0118_0c27;
      12'h028: return 32'h0005_1c65;
      12'h02c: return 32'h0862;
      12'h030: return 32'h090b;
      default: return 32'h0;
    endcase
  endfunction

  protected task expect_reset_values(string when_);
    for (int offset = 0; offset <= 'h30; offset += 4) expect_read(12'(offset), after_reset(12'(offset)), when_);
    for (int offset = 'h40; offset <= 'h64; offset += 4) expect_read(12'(offset), 32'h0, when_);
  endtask
endclass

// What REG-RESET, REG-ACCESS, REG-LIMITS and REG-REFUSED share. The DRAM stays in reset, and the block disabled, but for the end of
// REG-ACCESS and REG-LIMITS, which start the DRAM before they enable the block (9.2#1).
virtual class ddr_mc_field_test extends ddr_mc_directed_test;
  typedef struct { bit [11:0] offset; int low, width, first, last; } field_t;

  protected field_t    fields[$];                      // section 4.3, but for CTRL, PINS and SW_CMD
  protected bit [31:0] zeros[bit [11:0]], ones[bit [11:0]];                    // the bits that have been written so
  protected bit [31:0] kept[bit [11:0]];               // what each setting has to be, from the writes of this test alone

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  protected function void add(bit [11:0] offset, int low, int width, int first, int last);
    fields.push_back('{offset, low, width, first, last});
  endfunction

  virtual task body();
    add(12'h014, 0, 8, 0, 255);
    add(12'h018, 0, 2, 0, 2);   add(12'h018, 4, 2, 0, 2);
    add(12'h01c, 0, 13, 64, 8191); add(12'h01c, 16, 3, 0, 7);
    add(12'h020, 0, 5, 4, 31);  add(12'h020, 8, 5, 4, 31);  add(12'h020, 16, 6, 16, 63); add(12'h020, 24, 4, 4, 15);
    add(12'h024, 0, 7, 20, 127); add(12'h024, 8, 5, 8, 31); add(12'h024, 16, 10, 64, 1023);
    add(12'h028, 0, 4, 4, 15);  add(12'h028, 4, 4, 4, 15);  add(12'h028, 8, 6, 16, 63);  add(12'h028, 16, 4, 4, 15);
    add(12'h02c, 0, 4, 1, 15);  add(12'h02c, 4, 4, 1, 15);  add(12'h02c, 8, 5, 4, 31);
    add(12'h030, 0, 5, 9, 24);  add(12'h030, 8, 5, 9, 20);
    add(12'h044, 0, 3, 0, 7);
    foreach (fields[n]) begin kept[fields[n].offset] = after_reset(fields[n].offset); zeros[fields[n].offset] = '0; ones[fields[n].offset] = '0; end
    steps();
  endtask

  pure virtual task steps();

  protected task write_setting(bit [11:0] offset, bit [31:0] data, bit refused, string when_);
    bit [31:0] was = kept[offset];
    expect_write(offset, data, refused, when_);
    expect_read(offset, refused ? was : data, when_);
    if (refused) return;
    kept[offset] = data;
    zeros[offset] |= ~data; ones[offset] |= data;
  endtask

  protected function bit [31:0] with_field(bit [31:0] word, field_t f, int value);
    return word & ~(((32'h1 << f.width) - 1) << f.low) | 32'(value) << f.low;
  endfunction

  // For each state count only a witnessed attempt, the expected disposition and the exact readback.
  protected task limits_in(int state);
    int tried = 0;
    foreach (fields[n]) begin
      field_t f = fields[n];
      bit [31:0] base = kept[f.offset];
      int values[4] = '{f.first, f.last, f.first - 1, f.last + 1};
      if (state == 0) write_setting(f.offset, with_field(base, f, f.first + 1), 1'b0, "an interior value");
      foreach (values[k]) begin
        bit refused, read_refused;
        bit [31:0] data, want, value;
        bit blocked = k >= 2 || (state != 0 && f.offset != R_INT_ENABLE);
        if (values[k] < 0 || values[k] >= (1 << f.width)) continue;
        data = with_field(base, f, values[k]);
        if (data == kept[f.offset]) `uvm_error("REG_LIMIT", $sformatf("field %h bit %0d already has %0d in state %0d", f.offset, f.low, values[k], state))
        want = blocked ? kept[f.offset] : data;
        raw_access(1'b1, f.offset, data, 4'hf, refused, value);
        raw_access(1'b0, f.offset, 0, 4'hf, read_refused, value);
        if (refused !== blocked || read_refused || value !== want)
          `uvm_error("REG_LIMIT", $sformatf("state %0d, write %h at %h, PSLVERR %b expected %b, read %h expected %h", state, data, f.offset, refused, blocked, value, want))
        else tried++;
        kept[f.offset] = want;
      end
      if (state == 0) write_setting(f.offset, base, 1'b0, "the value after a reset");
    end
    if (state != 0) begin
      expect_write(R_PINS, 32'h2, 1'b1, "restricted writes");
      expect_write(R_SW_CMD, 32'h2_0000, 1'b1, "restricted writes");
      expect_read(R_PINS, 32'h3, "after the refused write");
    end
    `uvm_info("FIELD_LIMITS", $sformatf("state %0d, %0d endpoint and neighbour checks", state, tried), UVM_LOW)
    goals.hit($sformatf("each limit was met from both sides in state %0d", state), tried == 65);
  endtask

  protected task wait_idle();
    bit        refused;
    bit [31:0] value;
    repeat (longest_wait) begin
      raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value);
      if (!value[0]) return;
    end
    `uvm_error("HANG", "STATUS.BUSY stays 1")
  endtask

  // A legal value of a field, with a bit that did not have this value yet while there is one
  protected function int legal_value(int n);
    bit [31:0] mask = (32'h1 << fields[n].width) - 1;
    bit [31:0] was_0 = zeros[fields[n].offset] >> fields[n].low, was_1 = ones[fields[n].offset] >> fields[n].low;
    repeat (200) begin
      legal_value = $urandom_range(fields[n].last, fields[n].first);
      if ((was_0 & was_1 & mask) == mask || (((legal_value & ~was_1) | (~legal_value & ~was_0)) & mask) != 0) break;
    end
  endfunction

  protected task legal_values();
    repeat (12)
      for (int offset = 'h14; offset <= 'h44; offset += 4) begin
        bit [31:0] data = $urandom, stored = '0;
        bit [11:0] at = 12'(offset);
        bit        any = 1'b0;
        // The reserved bits are random. They read as 0 (section 4.1)
        foreach (fields[n]) if (fields[n].offset == at) begin
          int value = legal_value(n);
          data = with_field(data, fields[n], value); stored = with_field(stored, fields[n], value);
          any = 1'b1;
        end
        if (!any) continue;
        expect_write(at, data, 1'b0, "a legal value");
        expect_read(at, stored, "a legal value");
        kept[at] = stored; zeros[at] |= ~stored; ones[at] |= stored;
      end
  endtask
endclass

// REG-RESET: every register after the first reset, and after a reset that follows writes of other values
class t_reset_values extends ddr_mc_field_test;
  `uvm_component_utils(t_reset_values)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task steps();
    goals.need("every register was read after both resets");
    expect_reset_values("after the first reset");
    legal_values();
    reset_block(1);
    expect_reset_values("after a reset that follows writes");
    goals.hit("every register was read after both resets");
  endtask
endclass

// REG-ACCESS: each bit of the settings with both values, random reserved bits, and the registers that ignore a write or read as 0.
// The actual transitions of bits that a write of 1 clears are checked by t_events, t_irq and t_log.
class t_access extends ddr_mc_field_test;
  protected bit [31:0] low[bit [11:0]], high[bit [11:0]];

  protected task watch_writes();
    forever begin
      ddr_mc_ports_t s;
      @(cfg.probe.cb);
      s = cfg.probe.cb.now;
      if (s.rst_n && s.psel && s.penable && s.pready && s.pwrite && !s.pslverr) begin
        if (!low.exists(s.paddr)) begin low[s.paddr] = '0; high[s.paddr] = '0; end
        low[s.paddr] |= ~s.pwdata; high[s.paddr] |= s.pwdata;
      end
    end
  endtask

  `uvm_component_utils(t_access)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task steps();
    bit [11:0] ignores[8] = '{12'h000, 12'h008, 12'h04c, 12'h050, 12'h054, 12'h058, 12'h05c, 12'h060};
    bit        all_written = 1'b1;
    goals.need("each writable bit was written with 0 and with 1");
    fork watch_writes(); join_none
    legal_values();
    foreach (ignores[n]) for (int k = 0; k < 2; k++) begin
      bit [31:0] was;
      bit        refused;
      raw_access(1'b0, ignores[n], 0, 4'hf, refused, was);
      expect_write(ignores[n], k ? '1 : '0, 1'b0, "a read-only register");
      expect_read(ignores[n], was, "a read-only register after a write");
    end
    expect_read(R_SW_CMD, 32'h0, "a write-only register");
    expect_read(R_STAT_CLEAR, 32'h0, "a write-only register");
    expect_write(R_PINS, 0, 1'b0, "before starting the DRAM");
    start_dram();
    disable_block();
    // A PRECHARGE with WAIT zero, then a REFRESH with the longest WAIT and every forwarded bit high.
    expect_write(R_SW_CMD, 32'h4_0000, 1'b0, "PRECHARGE");
    clk_rst.wait_cycles(16);
    expect_write(R_SW_CMD, 32'hfff3_ffff, 1'b0, "REFRESH");
    wait_idle();
    for (int k = 0; k < 2; k++) begin
      expect_write(R_STAT_CLEAR, 32'(k), 1'b0, "clear counters");
      expect_write(R_INT_STATUS, k ? 7 : 0, 1'b0, "clear events");
      expect_write(R_ERR_INFO, k ? 3 : 0, 1'b0, "clear the error log");
    end
    for (int at = 0; at <= 'h64; at += 4) begin
      bit [11:0] offset = 12'(at);
      bit [31:0] mask = stored_bits(offset);
      case (offset)
        R_SW_CMD: mask = 32'hfff7_ffff;
        R_STAT_CLEAR: mask = 1;
        R_INT_STATUS: mask = 7;
        R_ERR_INFO: mask = 3;
        default: ;
      endcase
      if (mask != 0 && (!low.exists(offset) || (low[offset] & high[offset] & mask) != mask)) begin
        all_written = 1'b0;
        `uvm_error("ACCESS", $sformatf("at %h, writable %h, written low %h, high %h", offset, mask, low[offset], high[offset]))
      end
    end
    goals.hit("each writable bit was written with 0 and with 1", all_written);
  endtask
endclass

// REG-LIMITS
class t_field_limits extends ddr_mc_field_test;
  `uvm_component_utils(t_field_limits)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Interior values in the restricted states make both legal endpoints differ from the old field.
  virtual function void choose();
    super.choose();
    settings.speed = DDR4_2400;
    settings.map_rows = 1; settings.postpone = 3;
  endfunction

  virtual task steps();
    for (int k = 0; k < 3; k++) goals.need($sformatf("each limit was met from both sides in state %0d", k));
    limits_in(0);
    start_dram();
    expect_write(R_INT_ENABLE, 3, 1'b0, "an interior value");
    foreach (kept[offset]) begin
      bit refused;
      bit [31:0] was;
      raw_access(1'b0, offset, 0, 4'hf, refused, was);
      kept[offset] = was;
    end
    expect_read(R_CTRL, 32'h1, "before the enabled attempts");
    limits_in(1);
    expect_write(R_CTRL, 32'h1, 1'b0, "an enable of the enabled block");
    expect_write(R_CTRL, 32'h0, 1'b0, "the disable");
    wait_idle();
    expect_write(R_SW_CMD, 32'd4000 << 20 | 32'h2_0000, 1'b0, "a command of software");
    expect_read(R_STATUS, 32'h1, "before the busy attempts");
    limits_in(2);
    expect_read(R_STATUS, 32'h1, "after the busy attempts");
    expect_write(R_CTRL, 32'h1, 1'b1, "an enable while a command of software waits");
    expect_read(R_CTRL, 32'h0, "after a refused enable");
    wait_idle();
  endtask
endclass

// REG-REFUSED: each value of PSTRB but 0xF at registers of three kinds, and the offsets without a register
class t_refused_access extends ddr_mc_field_test;
  `uvm_component_utils(t_refused_access)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task steps();
    bit [11:0] none[$] = '{12'h034, 12'h038, 12'h03c, 12'h068, 12'h06c, 12'h080, 12'h100, 12'h400, 12'h800, 12'hffc};
    goals.need("offsets between the registers and after the last one were refused");
    legal_values();
    for (int strb = 0; strb < 15; strb++) begin
      bit [31:0] was = kept[R_SCHED];
      expect_write(R_SCHED, ~was, 1'b1, "strobes", 4'(strb));
      expect_read(R_SCHED, was, "after a write with strobes");
      expect_write(R_ID, 32'h0, 1'b1, "strobes at a read-only register", 4'(strb));
      expect_write(R_STAT_CLEAR, 32'h1, 1'b1, "strobes at a write-only register", 4'(strb));
    end
    for (int offset = 0; offset <= 'h64; offset += 4) for (int k = 1; k < 4; k++) none.push_back(12'(offset + k));
    foreach (none[n]) begin
      bit        refused;
      bit [31:0] value;
      raw_access(1'b0, none[n], 0, 4'hf, refused, value);
      if (!refused || value != 0) `uvm_error("REG_NONE", $sformatf("a read at %h, where no register is, returns %h with PSLVERR %b", none[n], value, refused))
      expect_write(none[n], $urandom, 1'b1, "an offset without a register");
    end
    foreach (fields[n]) expect_read(fields[n].offset, kept[fields[n].offset], "after refused writes");
    goals.hit("offsets between the registers and after the last one were refused");
  endtask
endclass

// SW-01: each of the four values of PINS after each other one. A DRAM forbids some of these changes, so none is at the pins until
// they are over. Then the DRAM gets its power-up, and the start and a few bursts show that it is there.
// Three rules of ddr_rules are off at both places while no DRAM is at the pins, and at no other time: RESET_LOW, CKE_WAIT and
// CKE_DROP. Their clauses in section 5.3 bind the software that starts a DRAM, and without one they bind nobody. All 12 changes
// are not possible without breaking them: CKE falls while RESET_N is 1 in one of them. The test checks that they are on again.
class t_pins extends ddr_mc_directed_test;
  protected bit [15:0] seen;                           // the changes, {from, to}
  protected bit [1:0]  wanted, last;                   // {CKE, RESET_N}: of the last write, and of the last cycle
  protected int        since = -1;                     // cycles after the edge at which the last write took effect
  protected rules_t    on[2];                          // the switches of both checkers before the test

  localparam rules_t NO_DRAM = rules_t'(1) << RESET_LOW | rules_t'(1) << CKE_WAIT | rules_t'(1) << CKE_DROP;

  `uvm_component_utils(t_pins)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes"), reads = ddr_mc_list_seq::type_id::create("reads");
    ddr_mc_mirror   mirror = new;
    bit [3:0]       order[$];
    goals.need("each of the 12 changes of the two bits came"); goals.need("the DRAM worked after its power-up");
    foreach (on[at_pins]) on[at_pins] = rules.switches(1'(at_pins));
    attach(1'b0);
    fork
      forever begin
        @(cfg.probe.cb);
        look(cfg.probe.cb.now);
      end
    join_none
    for (int change = 0; change < 16; change++) if (change[3:2] != change[1:0]) order.push_back(4'(change));
    order.shuffle();
    foreach (order[n]) begin
      write_pins(order[n][3:2]);
      write_pins(order[n][1:0]);
    end
    write_pins(2'b00);
    goals.hit("each of the 12 changes of the two bits came", (seen | 16'h8421) == '1);
    since = -1;
    attach(1'b1);
    look_at_switches("with the DRAM at the pins again");
    start_dram();
    for (int k = 0; k < 8; k++) begin
      void'(writes.add(1'b1, k, 32'h1000 * k, 4));
      void'(reads.add(1'b0, k, 32'h1000 * k, 4));
    end
    run_axi(writes);
    mirror.write_all(writes);
    run_axi(reads);
    mirror.compare_all(reads);
    goals.hit("the DRAM worked after its power-up");
  endtask

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    look_at_switches("at the end of the test");
  endfunction

  // Away from the edges of CK, which come every eighth of a cycle
  protected task attach(bit there);
    clk_rst.wait_cycles(10);
    #(clk_rst.half / 8);
    if (there) foreach (on[at_pins]) rules.set_switches(1'(at_pins), on[at_pins]);
    memory.attach(there);
    if (!there) foreach (on[at_pins]) rules.switch_off(1'(at_pins), NO_DRAM);
    clk_rst.wait_cycles(1);
  endtask

  protected function void look_at_switches(string when_);
    foreach (on[at_pins])
      if (rules.switches(1'(at_pins)) !== on[at_pins] || (on[at_pins] & NO_DRAM) != NO_DRAM)
        `uvm_error("SWITCHES", $sformatf("%s, the switches of ddr_rules are %h, and before the test they were %h (%0d: at the pins)", when_, rules.switches(1'(at_pins)), on[at_pins], at_pins))
  endfunction

  protected task write_pins(bit [1:0] value);
    bit [1:0] from = {cfg.probe.now.phy_cke, cfg.probe.now.phy_reset_n};
    expect_write(R_PINS, 32'(value), 1'b0, "PINS");
    clk_rst.wait_cycles($urandom_range(12, 3));
    expect_read(R_PINS, 32'(value), "PINS after its write");
    seen[{from, value}] = 1'b1;
  endtask

  // Section 5.2: the new values stand at the outputs from the second cycle after the edge on, and until then each bit changes once
  protected function void look(ddr_mc_ports_t p);
    bit [1:0] pins = {p.phy_cke, p.phy_reset_n};
    if (since >= 0) begin
      since++;
      if (((last ^ pins) & ~(last ^ wanted)) != 0) `uvm_error("PINS_TWICE", $sformatf("phy_cke and phy_reset_n go from %b to %b, and PINS has %b", last, pins, wanted))
      if (since >= 2 && pins !== wanted) `uvm_error("PINS_LATE", $sformatf("phy_cke and phy_reset_n are %b in cycle %0d after the edge, and PINS has %b", pins, since, wanted))
    end
    if (p.psel && p.penable && p.pready && p.pwrite && !p.pslverr && p.paddr == R_PINS) begin wanted = p.pwdata[1:0]; since = 0; end
    last = pins;
  endfunction
endclass

// RST-01: every register and every output of the table in chapter 3 has another value, and then rst_n is 0 for 1, 2 or 10
// edges. Before that a pulse of rst_n between two edges changes nothing. The scoreboard compares the outputs after each reset.
class t_reset_state extends ddr_mc_directed_test;
  protected bit [13:0] seen;                           // the outputs that have left their value after a reset

  `uvm_component_utils(t_reset_state)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    int edges[3] = '{1, 2, 10};
    goals.need("every output had another value before the reset"); goals.need("every register had another value before the reset");
    edges.shuffle();
    fork
      forever begin
        @(cfg.probe.cb);
        seen |= {cfg.probe.cb.now.arready, cfg.probe.cb.now.awready, cfg.probe.cb.now.wready, cfg.probe.cb.now.rvalid, cfg.probe.cb.now.bvalid, cfg.probe.cb.now.irq,
                 cfg.probe.cb.now.pslverr, cfg.probe.cb.now.prdata != 0, cfg.probe.cb.now.phy_reset_n, cfg.probe.cb.now.phy_cke, cfg.probe.cb.now.phy_cs_n != 4'hf,
                 cfg.probe.cb.now.phy_wrdata_en != 0, cfg.probe.cb.now.phy_rddata_en != 0, 1'b1};
      end
    join_none
    foreach (edges[n]) begin
      bit [31:0] was[bit [11:0]];
      change_everything();
      check_others(was);
      pulse();
      foreach (was[offset]) if (offset != R_STAT_CYCLES && offset != R_STAT_REF && offset != R_STATUS) expect_read(offset, was[offset], "after a pulse of rst_n without an edge");
      goals.hit("every output had another value before the reset", seen == '1);
      reset_block(edges[n]);
      seen = '0;
      expect_reset_values($sformatf("after a reset of %0d edges", edges[n]));
    end
  endtask

  protected task change_everything();
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list");
    limits_t        l = device_limits(1600);
    bit             refused;
    bit [31:0]      value;
    start_dram();
    void'(list.add(1'b1, 1, 32'h100, 4)); void'(list.add(1'b0, 2, 32'h100, 4)); void'(list.add(1'b1, 5, 32'h203, 2, 1));
    list.one_by_one = 1'b1;
    run_axi(list);
    disable_block();
    l.trcd++; l.trp++; l.tras++; l.trtp++; l.trc++; l.twr++; l.trfc++; l.trrd_s++; l.trrd_l++; l.tfaw++; l.tccd_l++; l.twtr_s++; l.twtr_l++; l.trtw++; l.cl++; l.cwl++;
    write_limits(l);
    expect_write(R_SCHED, 32'h7, 1'b0, "a change before the reset");
    expect_write(R_MAP, 32'h12, 1'b0, "a change before the reset");
    expect_write(R_REFRESH, 32'h3_0400, 1'b0, "a change before the reset");
    expect_write(R_INT_ENABLE, 32'h7, 1'b0, "a change before the reset");
    expect_write(12'h034, 32'h0, 1'b1, "a refused write");
    // The last command of software waits for longer than the rest of this part takes, so STATUS.BUSY is 1 at the reset
    raw_access(1'b1, R_SW_CMD, 32'd3000 << 20 | 32'h2_0000, 4'hf, refused, value);
  endtask

  protected task check_others(ref bit [31:0] was[bit [11:0]]);
    bit        refused;
    bit [31:0] value;
    int        changed = 0, all = 0;
    for (int offset = 4; offset <= 'h60; offset += 4) begin
      if (offset inside {'h34, 'h38, 'h3c, R_SW_CMD}) continue;
      raw_access(1'b0, 12'(offset), 0, 4'hf, refused, value);
      was[12'(offset)] = value;
      if (offset == R_CTRL) continue;                  // the settings can change only while it is 0
      all++;
      if (value != after_reset(12'(offset))) changed++;
      else `uvm_info("SAME", $sformatf("the register at %h still has its reset value %h", offset, value), UVM_LOW)
    end
    goals.hit("every register had another value before the reset", changed == all);
  endtask

  protected task pulse();
    @(posedge clk_rst.clk);
    #(clk_rst.half * 0.4) clk_rst.rst_n = 1'b0;
    #(clk_rst.half * 0.8) clk_rst.rst_n = 1'b1;
    @(posedge clk_rst.clk);
  endtask
endclass

// INT-02: each event with INT_ENABLE at 0 and at 7. INT_STATUS has the bit of the event and no other one, and irq follows. The time
// of the bit is judged by the scoreboard.
class t_events extends ddr_mc_directed_test;
  protected bit [2:0] enables[$];
  protected int saturated;
  protected bit [2:0] raised, alone, silent;           // the events that raised irq, those that did so alone, and those that were 1 without it

  `uvm_component_utils(t_events)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    enables = '{0, 7};
    goals.need("each event came with INT_ENABLE at 0 and at 7");
    each_event();
    goals.hit("each event came with INT_ENABLE at 0 and at 7", raised == '1 && silent == '1);
  endtask

  protected task each_event();
    goals.need("all three event bits were seen high and cleared");
    fork watch_clears(R_INT_STATUS); join_none
    goals.need("a further interval ended at debt 9 without a new REF_LATE");
    enables.shuffle();
    start_dram();
    foreach (enables[n]) begin
      expect_write(R_INT_ENABLE, 32'(enables[n]), 1'b0, "INT_ENABLE");
      clear_status(3'h7);
      refused_burst(1'b0); check_event(enables[n], 3'b001, "a refused read");
      refused_burst(1'b1); check_event(enables[n], 3'b001, "a refused write");
      disable_block();     check_event(enables[n], 3'b100, "the end of the work after a disable");
      software_command();  check_event(enables[n], 3'b100, "the end of a command of software");
      if (enables[n] inside {0, 2, 5, 7}) late_refresh(enables[n]);    // 9 intervals, and 9 long TRFC after them. The scoreboard judges irq all the time
      resume_block();                                  // its commands of software set the bit IDLE, too
    end
    goals.hit("all three event bits were seen high and cleared", cleared == '1);
    goals.hit("a further interval ended at debt 9 without a new REF_LATE", saturated >= 2);
  endtask

  protected task clear_status(bit [2:0] bits);
    expect_write(R_INT_STATUS, 32'(bits), 1'b0, "INT_STATUS");
  endtask

  // The bit is there, irq follows, a write of 0 or to the other bits changes nothing, and a write of 1 clears it
  protected task check_event(bit [2:0] enable, bit [2:0] event_bit, string what);
    clk_rst.wait_cycles(4);
    expect_read(R_INT_STATUS, 32'(event_bit), what);
    if (cfg.irq.vif.irq !== |(enable & event_bit)) `uvm_error("IRQ", $sformatf("irq is %b after %0s, with INT_ENABLE %b", cfg.irq.vif.irq, what, enable))
    if (enable == event_bit && cfg.irq.vif.irq === 1'b1) alone |= event_bit;
    if (cfg.irq.vif.irq === 1'b1) raised |= event_bit;
    if ((enable & event_bit) == 0 && cfg.irq.vif.irq === 1'b0) silent |= event_bit;
    clear_status(~event_bit);
    clear_status(3'h0);
    expect_read(R_INT_STATUS, 32'(event_bit), {what, ", after a write of 0"});
    clear_status(event_bit);
    expect_read(R_INT_STATUS, 32'h0, {what, ", after the clear"});
    clk_rst.wait_cycles(1);
    if (cfg.irq.vif.irq !== 1'b0) `uvm_error("IRQ", $sformatf("irq is %b after the clear", cfg.irq.vif.irq))
  endtask

  protected task refused_burst(bit write);
    ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
    void'(one.add(write, $urandom_range(15), addr_t'($urandom) & 32'h3fff_ff80, 4, 3, $urandom_range(1) ? WRAP : FIXED));
    run_axi(one);
  endtask

  protected task software_command();
    bit        refused;
    bit [31:0] value;
    // PRECHARGE of all banks, with a wait of 5 cycles
    raw_access(1'b1, R_SW_CMD, 32'd5 << 20 | 32'h4_0400, 4'hf, refused, value);
    clk_rst.wait_cycles(14);
  endtask

  // An interval of 64 cycles and a TRFC of 256: the debt grows to 9 although the block sends REFRESH commands all the time. The
  // DRAM of this test allows them, because their number in two of its own intervals stays below 17
  protected task late_refresh(bit [2:0] enable);
    limits_t l = device_limits(1600), slow = l;
    slow.trfc = 1023;
    write_limits(slow);
    expect_write(R_REFRESH, 32'h7_0040, 1'b0, "a short interval");
    enable_block();
    clk_rst.wait_cycles(920);
    check_late(enable);
    disable_block();
    clear_status(3'h7);
    write_limits(l);
    expect_write(R_REFRESH, 32'h7_0618, 1'b0, "the interval of the device");
  endtask

  // The debt stays at 9, but the bit comes only when it becomes 9
  protected task check_late(bit [2:0] enable);
    bit        refused;
    bit [31:0] value;
    int before_tick = refreshes();
    expect_read(R_STATUS, 32'h90, "debt has reached 9");
    raw_access(1'b0, R_INT_STATUS, 0, 4'hf, refused, value);
    if (refused || value != 32'h2) `uvm_error("LATE", $sformatf("INT_STATUS is %h after nine intervals of a refresh that comes too late", value))
    if (cfg.irq.vif.irq !== enable[1]) `uvm_error("IRQ", $sformatf("irq is %b with REF_LATE and INT_ENABLE %b", cfg.irq.vif.irq, enable))
    if (enable == 3'b010 && cfg.irq.vif.irq === 1'b1) alone[1] = 1'b1;
    if (cfg.irq.vif.irq === 1'b1) raised[1] = 1'b1;
    if (!enable[1] && cfg.irq.vif.irq === 1'b0) silent[1] = 1'b1;
    clear_status(3'h2);
    expect_read(R_INT_STATUS, 0, "REF_LATE was cleared");
    // More than one interval with no REFRESH proves that the debt stayed at 9 across a further tick.
    clk_rst.wait_cycles(65);
    expect_read(R_STATUS, 32'h90, "debt saturated");
    expect_read(R_INT_STATUS, 0, "no new REF_LATE at saturation");
    if (refreshes() == before_tick) saturated++;
  endtask
endclass

// INT-01: the same events with each value of INT_ENABLE, so that each bit raises irq alone
class t_irq extends t_events;
  `uvm_component_utils(t_irq)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    enables = '{0, 1, 2, 3, 4, 5, 6, 7};
    goals.need("each bit alone raised irq, and was 1 without raising it");
    each_event();
    goals.hit("each bit alone raised irq, and was 1 without raising it", alone == '1 && silent == '1);
  endtask
endclass

// BAD-01: each shape that the block refuses, in both directions, inside the memory and outside, and the correct bursts at the
// ends of the memory, for each size of it
class t_shapes extends ddr_mc_directed_test;
  protected bit [2:0] last_bytes;
  `uvm_component_utils(t_shapes)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = 4000;
  endfunction

  virtual task body();
    int sizes[3] = '{0, 1, 2};
    goals.need("one beat wrote and read the last byte of each size");
    goals.need("the last line of the memory was served"); goals.need("the first address outside was refused");
    start_dram();
    sizes.shuffle();
    foreach (sizes[n]) begin
      disable_block();
      expect_write(R_MAP, 32'(sizes[n] << 4 | $urandom_range(2)), 1'b0, "the size of the memory");
      resume_block();
      one_size(addr_t'(32'h1000_0000) << sizes[n]);
    end
    goals.hit("one beat wrote and read the last byte of each size", last_bytes == '1);
  endtask

  protected task one_size(addr_t size);
    ddr_mc_list_seq list = ddr_mc_list_seq::type_id::create("list"), edge_ = ddr_mc_list_seq::type_id::create("edge_");
    int             reads_before, writes_before, refused_before = env.scoreboard.refused_bursts;
    int             fixed[3] = '{1, 2, 16}, wrap[4] = '{2, 4, 8, 16}, incr[3] = '{1, 2, 256};
    axi4_mgr_item   last_write, last_read, high_write, high_read, byte_write, byte_read;
    for (int write = 0; write < 2; write++)
      for (int outside = 0; outside < 2; outside++) begin
        foreach (fixed[k]) add(list, write, outside, size, fixed[k], 3, FIXED);
        foreach (wrap[k])  add(list, write, outside, size, wrap[k], 3, WRAP);
        for (int s = 0; s < 3; s++) foreach (incr[k]) add(list, write, outside, size, incr[k], s, INCR);
        if (outside) begin
          void'(list.add(write, $urandom_range(15), size, 1)); void'(list.add(write, $urandom_range(15), size, 2));
          void'(list.add(write, $urandom_range(15), 32'hffff_fff8, 1));
        end
      end
    list.items.shuffle();
    wait_served();
    clk_rst.wait_cycles(8);
    reads_before = count(ddr_pkg::READ); writes_before = count(ddr_pkg::WRITE);
    run_axi(list);
    wait_served();
    clk_rst.wait_cycles(8);
    if (count(ddr_pkg::READ) != reads_before || count(ddr_pkg::WRITE) != writes_before)
      `uvm_error("BAD_SERVED", $sformatf("%0d READ and %0d WRITE commands came with refused bursts", count(ddr_pkg::READ) - reads_before, count(ddr_pkg::WRITE) - writes_before))
    foreach (list.items[n]) check_answer(list.items[n], list.items[n].at.addr >= size ? DECERR : SLVERR);
    goals.hit("the first address outside was refused", env.scoreboard.refused_bursts - refused_before == list.items.size());

    last_write = edge_.add(1'b1, 1, size - 16, 2);
    high_write = edge_.add(1'b1, 1, size - 8, 1);
    byte_write = edge_.add(1'b1, 1, size - 1, 1);
    byte_write.data[0][63:56] = ~high_write.data[0][63:56];
    run_axi(edge_);
    edge_ = ddr_mc_list_seq::type_id::create("edge_");
    last_read = edge_.add(1'b0, 2, size - 16, 1);
    high_read = edge_.add(1'b0, 2, size - 8, 1);
    byte_read = edge_.add(1'b0, 2, size - 1, 1);
    run_axi(edge_);
    if (last_write.worst() != OKAY || last_read.worst() != OKAY || last_read.data[0] !== last_write.data[0]) `uvm_error("BAD_EDGE", "the last line of the memory does not keep its data")
    goals.hit("the last line of the memory was served", last_read.worst() == OKAY);
    if (byte_write.at.addr != size-1 || byte_read.at.addr != size-1 || byte_write.beats() != 1 || byte_read.beats() != 1 ||
        byte_write.strb[0] != 8'h80 || byte_write.worst() != OKAY || byte_read.worst() != OKAY ||
        byte_read.data[0][63:56] !== byte_write.data[0][63:56] || high_read.data[0] !== {byte_write.data[0][63:56], high_write.data[0][55:0]})
      `uvm_error("BAD_BYTE", $sformatf("the one-beat overwrite at %h did not preserve its neighbours", size - 1))
    else last_bytes |= size[30:28];
  endtask

  protected function int count(ddr_pkg::command_e kind);
    return env.scoreboard.commands.exists(kind) ? env.scoreboard.commands[kind] : 0;
  endfunction

  // Aligned to a page of 4 KiB, so that no burst crosses one
  protected function void add(ddr_mc_list_seq list, int write, int outside, addr_t size, int beats, int beat_size, bit [1:0] burst);
    addr_t addr = outside ? size + (addr_t'($urandom) & 32'h0fff_f000) : addr_t'($urandom) & (size - 1) & ~addr_t'(32'hfff);
    void'(list.add(1'(write), $urandom_range(15), addr, beats, beat_size, burst));
  endfunction

  protected function void check_answer(axi4_mgr_item t, bit [1:0] wanted);
    bit wrong = !t.completed() || t.resp.size() != (t.write ? 1 : t.beats());
    foreach (t.resp[n]) if (t.resp[n] != wanted) wrong = 1'b1;
    if (!t.write) foreach (t.data[n]) if (t.data[n] !== '0) wrong = 1'b1;
    if (wrong) `uvm_error("BAD_ANSWER", $sformatf("%s, and the response has to be %b with the data 0", t.convert2string(), wanted))
  endfunction
endclass

// LOG-01: one refused burst after the other, each with the log empty, with each ID, each value of the low address bits, both
// directions and both responses. A second one sets OVERFLOW and nothing else. The log changes at the edge of the address handshake
// (6.3#1), so an APB access goes along with each burst and reads the log in the very next cycle. The time from the start of both to
// the handshake is not known beforehand: each round corrects the one before it.
class t_log extends ddr_mc_directed_test;
  protected int cycle, taken_at, read_at;              // of the last address handshake, and of the last access to the log
  protected int lead = 2;                              // the cycles that the address waits, so that the access comes right after it

  `uvm_component_utils(t_log)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    bit [3:0]  kinds;
    bit [15:0] ids;
    bit [7:0]  low;
    int        order[64];
    bit [7:0]  next_cycle;                             // each direction, response and register of the log
    goals.need("both directions, both responses, each ID and each low address were logged");
    goals.need("VALID and OVERFLOW were each seen high and then cleared");
    goals.need("ERR_INFO and ERR_ADDR were read in the first cycle after the address, for each direction and response");
    fork watch(); watch_clears(R_ERR_INFO); join_none
    start_dram();
    foreach (order[n]) order[n] = n;
    order.shuffle();
    foreach (order[n]) begin
      ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one"), next = ddr_mc_list_seq::type_id::create("next");
      bit             write = order[n][0], outside = order[n][1];
      int unsigned    id = order[n] / 4;
      addr_t          addr = addr_t'($urandom) & 32'h3fff_ff80 | addr_t'((order[n] / 4 + order[n] / 32) % 8);
      bit [31:0]      info, value;
      bit             refused, look_at = next_cycle[{write, outside, 1'b0}];
      if (outside) addr |= addr_t'($urandom_range(3, 1)) << 30;
      one.add(write, id, addr, 1, outside ? 3 : $urandom_range(2), INCR).address_wait = lead;
      info = 32'(id) << 12 | (outside ? 32'h300 : 32'h200) | 32'(write) << 4;
      fork
        run_axi(one);
        raw_access(1'b0, look_at ? R_ERR_ADDR : R_ERR_INFO, 0, 4'hf, refused, value, 1);
      join
      if (read_at == taken_at + 1) begin
        next_cycle[{write, outside, look_at}] = 1'b1;
        if (refused || value !== (look_at ? addr : info | 32'h1)) `uvm_error("LOG_LATE", $sformatf("in the first cycle after the address %h the register at %h is %h", addr, look_at ? R_ERR_ADDR : R_ERR_INFO, value))
      end
      lead += read_at - taken_at - 1;
      if (lead < 0) lead = 0;
      expect_read(R_ERR_INFO, info | 32'h1, "one refused burst");
      expect_read(R_ERR_ADDR, addr, "one refused burst");
      if (n % 4 == 0) begin
        void'(next.add(~write, ~id, ~addr & 32'h3fff_fff8, 2, 3, FIXED));
        run_axi(next);
        expect_read(R_ERR_INFO, info | 32'h3, "two refused bursts");
        expect_read(R_ERR_ADDR, addr, "two refused bursts");
      end
      expect_write(R_ERR_INFO, 32'h1, 1'b0, "the clear of VALID");
      expect_read(R_ERR_INFO, info | (n % 4 == 0 ? 32'h2 : 32'h0), "after the clear of VALID");
      expect_write(R_ERR_INFO, 32'h2, 1'b0, "the clear of OVERFLOW");
      expect_read(R_ERR_INFO, info, "after both clears");
      goals.hit("VALID and OVERFLOW were each seen high and then cleared", cleared[1:0] == '1);
      expect_read(R_ERR_ADDR, addr, "after both clears");
      kinds[{write, outside}] = 1'b1; ids[id] = 1'b1; low[addr[2:0]] = 1'b1;
    end
    goals.hit("both directions, both responses, each ID and each low address were logged", kinds == '1 && ids == '1 && low == '1);
    goals.hit("ERR_INFO and ERR_ADDR were read in the first cycle after the address, for each direction and response", next_cycle == '1);
  endtask

  protected task watch();
    forever begin
      @(cfg.probe.cb);
      cycle++;
      if (cfg.probe.cb.now.awvalid && cfg.probe.cb.now.awready || cfg.probe.cb.now.arvalid && cfg.probe.cb.now.arready) taken_at = cycle;
      if (cfg.probe.cb.now.psel && cfg.probe.cb.now.penable && cfg.probe.cb.now.pready && cfg.probe.cb.now.paddr inside {R_ERR_INFO, R_ERR_ADDR}) read_at = cycle;
    end
  endtask
endclass
