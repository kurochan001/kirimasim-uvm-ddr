// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Takes the ports of the block together, so that the scoreboard and the performance monitor see one cycle as one value.
// The module fills the interface. An interface with other interfaces as its ports could not be a virtual one.
interface ddr_mc_probe_if (input logic clk);
  import ddr_mc_ports_pkg::*;

  ddr_mc_ports_t now;
  // From inside the block, for the coverage and ddr_mc_port_rules: STATUS.REF_DEBT and STATUS.BUSY. The top module drives them, and X says that no block is there
  logic [3:0]    ref_debt;
  logic          busy;
  // From the bench to ddr_mc_port_rules: it sets the counters STAT_* to this value in this cycle
  logic          counters_set = 1'b0;
  logic [31:0]   counters_to = '0;
  // ... and the test of SW-04 sends REFRESH commands of software closer than TRFC on purpose
  logic          close_refreshes = 1'b0;

  clocking cb @(posedge clk);
    default input #1step;
    input now, ref_debt, busy;
  endclocking
endinterface

module ddr_mc_probe (apb_if apb, axi4_if axi, irq_if irq, dfi_if dfi, ddr_mc_probe_if probe);
  always_comb begin
    probe.now.rst_n = apb.rst_n;
    probe.now.psel = apb.psel; probe.now.penable = apb.penable; probe.now.pwrite = apb.pwrite; probe.now.paddr = apb.paddr[11:0];
    probe.now.pwdata = apb.pwdata; probe.now.pstrb = apb.pstrb;
    probe.now.pready = apb.pready; probe.now.pslverr = apb.pslverr; probe.now.prdata = apb.prdata;
    probe.now.arvalid = axi.arvalid; probe.now.arready = axi.arready; probe.now.arid = axi.arid; probe.now.araddr = axi.araddr;
    probe.now.arlen = axi.arlen; probe.now.arsize = axi.arsize; probe.now.arburst = axi.arburst;
    probe.now.rvalid = axi.rvalid; probe.now.rready = axi.rready; probe.now.rlast = axi.rlast; probe.now.rid = axi.rid;
    probe.now.rdata = axi.rdata; probe.now.rresp = axi.rresp;
    probe.now.awvalid = axi.awvalid; probe.now.awready = axi.awready; probe.now.awid = axi.awid; probe.now.awaddr = axi.awaddr;
    probe.now.awlen = axi.awlen; probe.now.awsize = axi.awsize; probe.now.awburst = axi.awburst;
    probe.now.wvalid = axi.wvalid; probe.now.wready = axi.wready; probe.now.wlast = axi.wlast; probe.now.wdata = axi.wdata; probe.now.wstrb = axi.wstrb;
    probe.now.bvalid = axi.bvalid; probe.now.bready = axi.bready; probe.now.bid = axi.bid; probe.now.bresp = axi.bresp;
    probe.now.irq = irq.irq;
    probe.now.phy_reset_n = dfi.phy_reset_n; probe.now.phy_cke = dfi.phy_cke;
    probe.now.phy_cs_n = dfi.phy_cs_n; probe.now.phy_act_n = dfi.phy_act_n; probe.now.phy_bg = dfi.phy_bg; probe.now.phy_ba = dfi.phy_ba; probe.now.phy_a = dfi.phy_a;
    probe.now.phy_wrdata_en = dfi.phy_wrdata_en; probe.now.phy_rddata_en = dfi.phy_rddata_en;
    probe.now.phy_wrdata = dfi.phy_wrdata; probe.now.phy_wrdata_mask = dfi.phy_wrdata_mask;
    probe.now.phy_rddata = dfi.phy_rddata; probe.now.phy_rddata_valid = dfi.phy_rddata_valid;
  end
endmodule
