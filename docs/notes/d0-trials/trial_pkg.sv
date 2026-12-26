// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The trials of step D0 (docs/notes/d0-trials.md): one command slot of the DRAM, and the commands in it.
// One slot is one clock of the DRAM. The levels are those of a DDR4 device with 16 data pins.
package trial_pkg;
  typedef struct packed {
    logic        cs_n, act_n, bg;
    logic [1:0]  ba;
    logic [16:0] a;       // with act_n = 1, a[16:14] are RAS_n, CAS_n and WE_n
  } slot_t;

  localparam slot_t DESELECT = '{cs_n: 1'b1, act_n: 1'b1, bg: 1'b0, ba: 2'd0, a: 17'd0};
  localparam logic [2:0] MRS = 3'b000, REF = 3'b001, PRE = 3'b010, WR = 3'b100, RD = 3'b101, ZQC = 3'b110;

  function automatic slot_t activate(logic [2:0] bank, logic [15:0] row);
    return '{cs_n: 1'b0, act_n: 1'b0, bg: bank[2], ba: bank[1:0], a: {1'b0, row}};
  endfunction

  // Every other command: its three bits, and the address pins below them. a[10] is "all banks", "auto precharge" or "long"
  function automatic slot_t command(logic [2:0] op, logic [2:0] bank, logic [13:0] low);
    return '{cs_n: 1'b0, act_n: 1'b1, bg: bank[2], ba: bank[1:0], a: {op, low}};
  endfunction
endpackage
