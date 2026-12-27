// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The PHY interface of the block (sections 2.1 and 2.4 of the specification), with four phases in each cycle of clk.
// The block drives it, or a testbench in its place. The PHY answers with phy_rddata.
interface dfi_if (input logic clk, input logic rst_n);
  logic         phy_reset_n, phy_cke;
  logic [3:0]   phy_cs_n, phy_act_n, phy_bg;
  logic [7:0]   phy_ba;
  logic [67:0]  phy_a;
  logic [3:0]   phy_wrdata_en, phy_rddata_en;
  logic [127:0] phy_wrdata, phy_rddata;
  logic [15:0]  phy_wrdata_mask;
  logic         phy_rddata_valid;
endinterface
