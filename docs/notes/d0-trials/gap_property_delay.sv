// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Gap 2 of step D0: the number of clocks after ## is an argument of the property, and a local variable is set after
// it. With a parameter in the place of the argument the same property is accepted.
module tb;
  bit clk, go;
  always #5 clk = ~clk;
  property on_time(n);
    time due;
    @(posedge clk) go ##n (1'b1, due = $time) |-> $time - due < 1;
  endproperty
  ap: assert property (on_time(3));
  initial begin #100 $display("CHECKS 1"); $finish; end
endmodule
