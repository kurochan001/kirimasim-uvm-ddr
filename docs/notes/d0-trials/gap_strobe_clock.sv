// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Gap 1 of step D0: a port takes one bit of a net with two drivers, and an assertion uses it as its clock. An
// always block does the same without a problem. kirimasim 0.7.1, 0.7.3 and 0.7.4 stop with an internal error, and 0.7.5 runs it.
module strobe_rules (input wire strobe);
  timeunit 1ps; timeprecision 1ps;   // $time rounds to the unit
  int edges;
  ap: assert property (@(posedge strobe) 1'b1) begin
    edges++;
    if ($time != 10000 * edges - 5000) $error("rise %0d of the strobe seen at %0d ps", edges, $time);
  end
endmodule
module tb;
  logic drive = 0;
  wire [1:0] dqs;
  assign dqs = {1'b0, drive};   // the other bit never rises
  assign dqs = 2'bzz;
  strobe_rules u_rules (.strobe(dqs[0]));
  initial begin
    repeat (2) begin #5 drive = 1; #5 drive = 0; end
    #5 if (u_rules.edges != 2) $error("the assertion saw %0d edges of the strobe and not 2", u_rules.edges);
    $display("CHECKS %0d", u_rules.edges + 1);
    $finish;
  end
endmodule
