// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Gap 3 of step D0: an associative array whose elements are arrays of a fixed size, the plainest form of a memory
// that is held in pages. pages.sv has forms that are accepted.
module tb;
  logic [15:0] pages [bit [18:0]][1024];
  initial begin
    pages[3][5] = 16'h1234;
    if (pages[3][5] !== 16'h1234) $error("the word is wrong");
    $display("CHECKS 1");
    $finish;
  end
endmodule
