// Copyright (c) 2026 The kirimasim-uvm-template Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Gap G3, up to kirimasim 0.7.5: a fixed-size array whose elements are queues of an unpacked structure.
module tb;
  typedef struct { int a; int b; } pair_t;
  pair_t queues[2][$];
  pair_t out;
  initial begin
    queues[1].push_back('{1, 2});
    queues[1].push_back('{3, 4});
    queues[0].push_front('{5, 6});
    if (queues[0].size() != 1 || queues[1].size() != 2) $fatal(1, "wrong sizes %0d %0d", queues[0].size(), queues[1].size());
    out = queues[1].pop_front();
    if (out.a != 1 || out.b != 2) $fatal(1, "wrong first pair %0d %0d", out.a, out.b);
    queues[0][0].b = 7;
    if (queues[1][0].a != 3 || queues[1][0].b != 4 || queues[0][0].a != 5 || queues[0][0].b != 7) $fatal(1, "wrong contents");
    $display("b=%0d", queues[1][0].b);
    $finish;
  end
endmodule
