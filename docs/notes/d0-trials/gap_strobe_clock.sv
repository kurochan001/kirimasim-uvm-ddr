// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Gap 1 of step D0: a port takes one bit of a net with two drivers, and an assertion uses it as its clock. An
// always block does the same without a problem. kirimasim 0.7.1, 0.7.3 and 0.7.4 stop with an internal error, and 0.7.5 runs it.
module strobe_rules (input wire strobe);
  int edges;
  ap: assert property (@(posedge strobe) 1'b1) edges++;
endmodule
module tb;
  logic drive = 0;
  wire [1:0] dqs;
  assign dqs = {2{drive}};
  assign dqs = 2'bzz;
  strobe_rules u_rules (.strobe(dqs[0]));
  initial begin
    repeat (2) begin #5 drive = 1; #5 drive = 0; end
    #5 if (u_rules.edges != 2) $error("the assertion saw %0d edges of the strobe and not 2", u_rules.edges);
    $display("CHECKS 1");
    $finish;
  end
endmodule
