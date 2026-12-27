// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// mc_queue with random requests to few lines, against a queue of the bench
module automatic tb;
  parameter int unsigned QDEPTH = 8;
  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  int checks = 0;

  function automatic int between(int low, int high);
    return $urandom_range(high, low);
  endfunction
  function automatic bit chance(int percent);
    return between(0, 99) < percent;
  endfunction

  localparam int unsigned SLOT_W = 4;
  logic                     push = 1'b0, push_write = 1'b0, full;
  logic [2:0]               push_bank = '0;
  logic [15:0]              push_row = '0;
  logic [6:0]               push_col = '0;
  logic [SLOT_W-1:0]        push_slot = '0;
  logic [QDEPTH-1:0]        pop = '0, valid, ready, write;
  logic [3*QDEPTH-1:0]      bank;
  logic [16*QDEPTH-1:0]     row;
  logic [7*QDEPTH-1:0]      col;
  logic [SLOT_W*QDEPTH-1:0] slot;
  logic [8*QDEPTH-1:0]      passed;
  mc_queue #(.QDEPTH(QDEPTH), .SLOT_W(SLOT_W)) dut (.*);

  typedef struct packed {logic write; logic [25:0] line; logic [SLOT_W-1:0] slot; int passed;} entry_t;
  entry_t model [$];
  int fulls = 0, blocked = 0, middle = 0;

  initial begin
    repeat (2) @(posedge clk);
    #1 rst_n = 1'b1;
    for (int n = 0; n < 20000; n++) begin
      int busy = n / 2000 % 2 == 0 ? 80 : 35, taken = -1;
      entry_t next;
      #1 {push, pop} = '0;
      #1;
      checks++;
      if (full !== (model.size() == QDEPTH)) $error("FULL: %b with %0d requests", full, model.size());
      fulls += 32'(full);
      for (int i = 0; i < QDEPTH; i++) begin
        bit free = i < model.size();
        for (int j = 0; j < i && j < model.size(); j++) if (i < model.size() && model[j].line == model[i].line) free = 1'b0;
        checks++;
        if (valid[i] !== (i < model.size()) || ready[i] !== free) $error("READY: place %0d has valid %b and ready %b, expected %b", i, valid[i], ready[i], free);
        if (i < model.size()) begin
          if ({write[i], bank[3*i +: 3], row[16*i +: 16], col[7*i +: 7], slot[SLOT_W*i +: SLOT_W]} !== {model[i].write, model[i].line, model[i].slot}) $error("ENTRY: place %0d", i);
          if (32'(passed[8*i +: 8]) != model[i].passed) $error("PASSED: place %0d has %0d, expected %0d", i, passed[8*i +: 8], model[i].passed);
          if (!free) blocked++;
          else if (chance(100 - busy) && (i == 0 || model[0].passed < 255)) taken = i;
        end
      end
      if (taken >= 0) pop[taken] = 1'b1;
      if (!full && chance(busy)) begin
        next.write = chance(50);
        next.line = chance(70) ? 26'(between(0, 3)) : 26'($urandom);
        next.slot = 4'($urandom);
        next.passed = 0;
        push = 1'b1;
        {push_write, push_bank, push_row, push_col, push_slot} = {next.write, next.line, next.slot};
      end
      @(posedge clk);
      if (taken >= 0) begin
        for (int i = 0; i < taken; i++) model[i].passed++;
        model.delete(taken);
        middle += 32'(taken > 0);
      end
      if (push) model.push_back(next);
    end
    checks++;
    if (fulls == 0 || blocked == 0 || middle == 0) $error("COVER: %0d full, %0d blocked, %0d out of the middle", fulls, blocked, middle);
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
