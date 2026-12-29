// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Gap 3 of step D0: an associative array whose elements are arrays of a fixed size, the plainest form of a memory
// that is held in pages. pages.sv has forms that every version accepts. kirimasim 0.7.1, 0.7.3 and 0.7.4 refuse this one, and 0.7.5 runs it.
module tb;
  logic [15:0] pages [bit [18:0]][1024];
  initial begin
    pages[3][5] = 16'h1234;
    pages[4][5] = 16'h5678;
    pages[3][6] = 16'h9abc;
    if (pages[3][5] !== 16'h1234 || pages[4][5] !== 16'h5678 || pages[3][6] !== 16'h9abc || pages.num() != 2) $error("a word is wrong");
    $display("CHECKS 1");
    $finish;
  end
endmodule
