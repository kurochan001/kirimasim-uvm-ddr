// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The pins between the PHY and one DDR4 SDRAM with 16 data pins and 2 bank groups of 4 banks. This is the slot for a model
// of the DRAM (docs/ddr/PLAN.md, "A foreign verification IP"): a model needs nothing but this interface and its settings.
//
// The PHY drives everything but dq and dqs, which the PHY drives for a WRITE and the DRAM for a READ. A side that does not
// drive them gives Z. Bit 0 of dqs and dm_n belongs to dq[7:0], bit 1 to dq[15:8].
interface ddr4_if;
  logic        ck_t, ck_c, reset_n, cke, cs_n, act_n, odt;
  logic        bg;
  logic [1:0]  ba;
  logic [16:0] a;          // with ACT_n at 1 the bits 16, 15 and 14 are RAS_n, CAS_n and WE_n
  logic [1:0]  dm_n;       // 0 for a byte that the DRAM keeps
  wire  [15:0] dq;
  wire  [1:0]  dqs_t, dqs_c;
endinterface
