// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Gap 1 of step D0: a port takes one bit of a net with two drivers, and an assertion uses it as its clock. An
// always block does the same without a problem.
module strobe_rules (input wire strobe);
  ap: assert property (@(posedge strobe) 1'b1);
endmodule
module tb;
  logic drive = 0;
  wire [1:0] dqs;
  assign dqs = {2{drive}};
  assign dqs = 2'bzz;
  strobe_rules u_rules (.strobe(dqs[0]));
  initial begin #5 drive = 1; #5 $display("CHECKS 1"); $finish; end
endmodule
