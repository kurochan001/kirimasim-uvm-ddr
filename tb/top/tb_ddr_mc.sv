// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The block with the bus agents in front of it, and the models of the PHY and of one DRAM behind it. The ports are those of
// section 2.1 of the specification.
module tb_ddr_mc;
  import uvm_pkg::*;
  import ddr_pkg::limits_t;
  import ddr_rules_pkg::*;
  import ddr_mc_test_pkg::*;

`ifndef QDEPTH
  `define QDEPTH 8
`endif

  clk_rst_if clk_rst ();
  wire clk = clk_rst.clk, rst_n = clk_rst.rst_n;

  apb_if          apb (.clk, .rst_n);
  axi4_if         axi (.clk, .rst_n);
  irq_if          irq (.clk, .rst_n);
  dfi_if          dfi (.clk, .rst_n);
  ddr4_if         pins ();
  ddr_mc_probe_if probe (.clk);
  ddr_mc_probe    u_probe (.apb, .axi, .irq, .dfi, .probe);

  ddr_mc #(.QDEPTH(`QDEPTH)) u_dut (
    .clk, .rst_n,
    .paddr(apb.paddr[11:0]), .psel(apb.psel), .penable(apb.penable), .pwrite(apb.pwrite), .pwdata(apb.pwdata), .pstrb(apb.pstrb),
    .pready(apb.pready), .prdata(apb.prdata), .pslverr(apb.pslverr),
    .s_axi_arid(axi.arid), .s_axi_araddr(axi.araddr), .s_axi_arlen(axi.arlen), .s_axi_arsize(axi.arsize), .s_axi_arburst(axi.arburst),
    .s_axi_arvalid(axi.arvalid), .s_axi_arready(axi.arready),
    .s_axi_rid(axi.rid), .s_axi_rdata(axi.rdata), .s_axi_rresp(axi.rresp), .s_axi_rlast(axi.rlast), .s_axi_rvalid(axi.rvalid), .s_axi_rready(axi.rready),
    .s_axi_awid(axi.awid), .s_axi_awaddr(axi.awaddr), .s_axi_awlen(axi.awlen), .s_axi_awsize(axi.awsize), .s_axi_awburst(axi.awburst),
    .s_axi_awvalid(axi.awvalid), .s_axi_awready(axi.awready),
    .s_axi_wdata(axi.wdata), .s_axi_wstrb(axi.wstrb), .s_axi_wlast(axi.wlast), .s_axi_wvalid(axi.wvalid), .s_axi_wready(axi.wready),
    .s_axi_bid(axi.bid), .s_axi_bresp(axi.bresp), .s_axi_bvalid(axi.bvalid), .s_axi_bready(axi.bready),
    .phy_reset_n(dfi.phy_reset_n), .phy_cke(dfi.phy_cke), .phy_cs_n(dfi.phy_cs_n), .phy_act_n(dfi.phy_act_n), .phy_bg(dfi.phy_bg), .phy_ba(dfi.phy_ba), .phy_a(dfi.phy_a),
    .phy_wrdata_en(dfi.phy_wrdata_en), .phy_wrdata(dfi.phy_wrdata), .phy_wrdata_mask(dfi.phy_wrdata_mask),
    .phy_rddata_en(dfi.phy_rddata_en), .phy_rddata(dfi.phy_rddata), .phy_rddata_valid(dfi.phy_rddata_valid),
    .irq(irq.irq));

  // The PHY returns a line in the second cycle after its last slot, as section 7.1 of the specification takes it
  ddr_phy  #(.DELAY_MIN(2), .DELAY_MAX(2)) u_phy  (.dfi, .pins);
  ddr_dram #(.ROW_BITS(16))                u_dram (.pins);

  // One ddr_rules at the PHY interface and one at the pins
  ddr_mc_checks u_checks (.apb, .axi, .dfi, .pins, .dram_cl(u_dram.cl), .dram_cwl(u_dram.cwl));

  // The only look inside the block: what its registers STATUS and STAT_* get
  assign probe.ref_debt = u_dut.u_regs.status_ref_debt_i;
  assign probe.busy = u_dut.u_regs.status_busy_i;
  ddr_mc_busy_count u_busy_count (.apb, .busy(u_dut.u_regs.status_busy_i), .count(u_dut.u_regs.stat_cycles_count_i));

  // The rules that hold in every cycle, and what shows that their cases occurred
  ddr_mc_port_rules u_port_rules (.probe, .stat_rd(u_dut.u_regs.stat_rd_count_i), .stat_wr(u_dut.u_regs.stat_wr_count_i), .stat_act(u_dut.u_regs.stat_act_count_i),
    .stat_ref(u_dut.u_regs.stat_ref_count_i));

  // What a test may ask or change of the models
  class memory_here extends ddr_mc_memory;
    virtual function logic [127:0] line(bit group, bit [1:0] bank, bit [15:0] row, bit [9:0] column);
      return u_dram.read_line(group, bank, row, column);
    endfunction
    virtual function void set_phy_delay(int least, int most);
      u_phy.delay_min = least; u_phy.delay_max = most;
    endfunction
    virtual function void set_row_bits(int bits);
      u_dram.row_bits = bits;
    endfunction
    virtual function int reports();
      return u_phy.reports + u_dram.reports;
    endfunction
    virtual function int seen(ddr_pkg::command_e command);
      return u_dram.seen[command];
    endfunction
    virtual function bit busy();
      return u_dram.busy();
    endfunction
    virtual function void attach(bit on);
      u_dram.attached = on;
    endfunction
  endclass

  // ... and of the two checkers
  class rules_here extends ddr_mc_rules;
    virtual function void set_device(limits_t device, settings_t phy, settings_t pins);
      u_checks.device = device; u_checks.phy_cfg = phy; u_checks.pin_cfg = pins;
    endfunction
    virtual function void set_limits(limits_t device);
      u_checks.device = device;
    endfunction
    virtual function void set_mode(int register, bit [13:0] value);
      u_checks.phy_cfg.mode[register] = value; u_checks.pin_cfg.mode[register] = value;
    endfunction
    virtual function void switch_off(bit at_pins, rules_t rules);
      if (at_pins) u_checks.pin_cfg.on &= ~rules; else u_checks.phy_cfg.on &= ~rules;
    endfunction
    virtual function void set_switches(bit at_pins, rules_t on);
      if (at_pins) u_checks.pin_cfg.on = on; else u_checks.phy_cfg.on = on;
    endfunction
    virtual function rules_t switches(bit at_pins);
      return at_pins ? u_checks.pin_cfg.on : u_checks.phy_cfg.on;
    endfunction
    virtual function rule_log log(bit at_pins);
      return at_pins ? u_checks.u_pin_rules.log : u_checks.u_phy_rules.log;
    endfunction
  endclass

  // The counters of section 5.10 jump to a value between two clock edges. The properties of mc_stats compare each edge with the one before
  // it, so no attempt of them begins at the edge before the jump. From the edge after it on they work again
  logic [31:0] jump_to;
  int          queue_most = 0;
  always @(posedge clk) if (rst_n === 1'b1 && $countones(u_dut.u_sched.valid) > queue_most) queue_most = $countones(u_dut.u_sched.valid);

  class inner_here extends ddr_mc_inner;
    virtual function int queue_depth();
      return `QDEPTH;                                  // of the build, and not what the design has made of it
    endfunction
    virtual function int queue_most();
      return tb_ddr_mc.queue_most;
    endfunction
    virtual task set_counters(bit [31:0] value);
      @(negedge clk) $assertoff(0, u_dut.u_stats);
      jump_to = value;
      @(posedge clk);
      @(negedge clk);
      force u_dut.u_stats.rd_count = jump_to;
      force u_dut.u_stats.wr_count = jump_to;
      force u_dut.u_stats.act_count = jump_to;
      force u_dut.u_stats.refresh_count = jump_to;
      force u_dut.u_stats.busy_count = jump_to;
      u_busy_count.wanted = jump_to;
      probe.counters_to = jump_to; probe.counters_set = 1'b1;          // ddr_mc_port_rules goes on from there
      #1step;
      release u_dut.u_stats.rd_count;
      release u_dut.u_stats.wr_count;
      release u_dut.u_stats.act_count;
      release u_dut.u_stats.refresh_count;
      release u_dut.u_stats.busy_count;
      $asserton(0, u_dut.u_stats);
      @(posedge clk);
      probe.counters_set <= 1'b0;
    endtask
  endclass

  initial begin
    static memory_here memory = new;
    static rules_here  rules = new;
    static inner_here  inner = new;
    uvm_config_db#(virtual clk_rst_if)::set(null, "uvm_test_top", "clk_rst", clk_rst);
    uvm_config_db#(virtual apb_if)::set(null, "uvm_test_top", "apb", apb);
    uvm_config_db#(virtual axi4_if)::set(null, "uvm_test_top", "axi", axi);
    uvm_config_db#(virtual irq_if)::set(null, "uvm_test_top", "irq", irq);
    uvm_config_db#(virtual ddr_mc_probe_if)::set(null, "uvm_test_top", "probe", probe);
    uvm_config_db#(ddr_mc_memory)::set(null, "uvm_test_top", "memory", memory);
    uvm_config_db#(ddr_mc_rules)::set(null, "uvm_test_top", "rules", rules);
    uvm_config_db#(ddr_mc_inner)::set(null, "uvm_test_top", "inner", inner);
    run_test();
  end
endmodule
