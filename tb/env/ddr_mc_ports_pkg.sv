// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Every port of ddr_mc in one cycle, but for clk (section 2.1 of the specification). The names are those of the ports.
package ddr_mc_ports_pkg;
  typedef struct packed {
    logic         rst_n;
    logic         psel, penable, pwrite, pready, pslverr;
    logic [11:0]  paddr;
    logic [31:0]  pwdata, prdata;
    logic [3:0]   pstrb;
    logic         arvalid, arready;
    logic [3:0]   arid;
    logic [31:0]  araddr;
    logic [7:0]   arlen;
    logic [2:0]   arsize;
    logic [1:0]   arburst;
    logic         rvalid, rready, rlast;
    logic [3:0]   rid;
    logic [63:0]  rdata;
    logic [1:0]   rresp;
    logic         awvalid, awready;
    logic [3:0]   awid;
    logic [31:0]  awaddr;
    logic [7:0]   awlen;
    logic [2:0]   awsize;
    logic [1:0]   awburst;
    logic         wvalid, wready, wlast;
    logic [63:0]  wdata;
    logic [7:0]   wstrb;
    logic         bvalid, bready;
    logic [3:0]   bid;
    logic [1:0]   bresp;
    logic         irq;
    logic         phy_reset_n, phy_cke;
    logic [3:0]   phy_cs_n, phy_act_n, phy_bg;
    logic [7:0]   phy_ba;
    logic [67:0]  phy_a;
    logic [3:0]   phy_wrdata_en, phy_rddata_en;
    logic [127:0] phy_wrdata;
    logic [15:0]  phy_wrdata_mask;
    logic [127:0] phy_rddata;
    logic         phy_rddata_valid;
  } ddr_mc_ports_t;
endpackage
