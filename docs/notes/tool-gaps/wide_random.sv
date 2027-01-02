// Copyright (c) 2026 The kirimasim-uvm-template Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// G25, up to kirimasim 0.7.5: random variables of more than 64 bits, and a default bin of a coverpoint of this width.
module tb;
  class item;
    rand bit [127:0] data;
    rand bit [99:0]  part;
    constraint c_part { part[99:90] == 10'h2a5; part[7:0] < 8'd4; }
  endclass
  bit [127:0] wide;
  covergroup cg;
    cp: coverpoint wide { bins low = {[0:3]}; bins other = default; }
  endgroup
  cg seen = new();

  initial begin
    automatic item it = new();
    automatic bit [127:0] ones = '0, zeros = '0, last = '0;
    automatic int same = 0;
    repeat (64) begin
      if (!it.randomize()) $fatal(1, "randomize() failed");
      if (it.part[99:90] != 10'h2a5 || it.part[7:0] >= 8'd4) $fatal(1, "the constraint does not hold: %h", it.part);
      ones |= it.data; zeros |= ~it.data; same += it.data == last; last = it.data;
    end
    if (ones != '1 || zeros != '1 || same != 0) $fatal(1, "a bit never changed: %h %h, %0d the same", ones, zeros, same);
    if (!it.randomize() with { data == 128'h1_0000_0000_0000_0000; }) $fatal(1, "randomize() with failed");
    if (it.data != 128'h1_0000_0000_0000_0000) $fatal(1, "wrong value %h", it.data);
    if (it.randomize() with { data[127:64] == 64'd1; data < 128'd5; }) $fatal(1, "a contradiction was solved");
    wide = 128'h1_0000_0000_0000_0000;                 // its low 64 bits alone would be in the bin low
    seen.sample();
    if (seen.get_inst_coverage() != 0.0) $fatal(1, "the value is not in the bin low");
    wide = 128'd2;
    seen.sample();
    if (seen.get_inst_coverage() != 100.0) $fatal(1, "the value is in the bin low");
    $display("done");
    $finish;
  end
endmodule
