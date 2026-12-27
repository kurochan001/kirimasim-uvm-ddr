// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Names that the models of the PHY and of the DRAM share with the monitors and the checker. It holds no number of a DRAM
// and no rule: each part takes those from the specification by itself.
package ddr_pkg;
  // The commands of section 2.4 of the specification. DES stands for a slot without a command, NONE for a code that is no
  // command of the table.
  typedef enum logic [3:0] {DES, ACTIVATE, READ, WRITE, PRECHARGE, PRECHARGE_ALL, REFRESH, MRS, ZQCL, NONE} command_e;

  // The limits, all in DRAM clocks except trefi, which is in cycles of clk as in the register REFRESH. The names are those
  // of the registers TIM0 to TIM3 and LAT (section 4.2) and of the waits of the start (section 5.3).
  typedef struct {
    int trcd, trp, tras, trtp, trc, twr, trfc, trrd_s, trrd_l, tfaw, tccd_l, twtr_s, twtr_l, trtw;
    int cl, cwl, trefi, row_bits;
    int txpr, tmrd, tmod, tzqinit, tdllk;
  } limits_t;
endpackage
