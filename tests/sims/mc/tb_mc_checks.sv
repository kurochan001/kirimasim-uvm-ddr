// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The two judgements of mc_check_pkg by themselves: the order of the requests against a search through all pairs, and the
// deadline of a REFRESH in every place around its end.
module automatic tb;
  import mc_check_pkg::*;
  int checks = 0;

  function automatic int between(int low, int high);
    return $urandom_range(high, low);
  endfunction

  // The order ---------------------------------------------------------------------------------------
  //
  // Eight requests come one after the other and get their commands in any order, but two of one direction to one line
  // in their order, as the bench takes it. stands[a][b]: the request a stands before b. No order is left when a request
  // stands before itself.
  localparam int N = 8;
  bit stands [N][N], write_of [N], sent [N], done [N], accepted [N];
  int line_of [N];

  function automatic bit no_order();
    bit reach [N][N];
    reach = stands;
    for (int k = 0; k < N; k++) for (int a = 0; a < N; a++) if (reach[a][k]) for (int b = 0; b < N; b++) if (reach[k][b]) reach[a][b] = 1'b1;
    for (int a = 0; a < N; a++) if (reach[a][a]) return 1'b1;
    return 1'b0;
  endfunction

  function automatic int oldest_unsent(bit write, int next);
    for (int n = 0; n < next; n++) if (write_of[n] == write && !sent[n]) return n;
    return next;
  endfunction

  function automatic void order_round(output bit wrong);
    order_check book = new();
    int next = 0, left = N, lines = between(1, 3), last [2];
    bit told, changed;
    wrong = 1'b0;
    last = '{-1, -1};
    stands = '{default: 1'b0};
    sent = '{default: 1'b0};
    done = '{default: 1'b0};
    for (int n = 0; n < N; n++) begin write_of[n] = 1'($urandom); line_of[n] = between(1, lines); end
    while (left > 0 && !wrong) begin
      int what = between(0, 9), pick;
      told = 1'b0;
      changed = 1'b0;
      if (next < N && what < 4) begin                        // an address: it comes after every response so far
        bit w = write_of[next];
        int newest = -1;
        for (int n = 0; n < next; n++) if (write_of[n] != w && done[n]) begin stands[n][next] = 1'b1; newest = n; changed = 1'b1; end
        if (last[w] >= 0) stands[last[w]][next] = 1'b1;
        last[w] = next;
        if (newest >= 0) told = book.put_before(w, newest, next);
        next++;
      end else if (what < 8) begin                           // a command
        pick = between(0, N - 1);
        if (pick < next && !sent[pick]) begin
          bit free = 1'b1;
          int newest = -1;
          for (int n = 0; n < pick; n++) if (!sent[n] && write_of[n] == write_of[pick] && line_of[n] == line_of[pick]) free = 1'b0;
          if (free) begin
            for (int n = 0; n < next; n++) if (sent[n] && write_of[n] != write_of[pick] && line_of[n] == line_of[pick]) begin stands[n][pick] = 1'b1; newest = n; changed = 1'b1; end
            sent[pick] = 1'b1;
            left--;
            if (newest >= 0) told = book.put_before(write_of[pick], newest, pick);
          end
        end
      end else begin                                         // a response: of a read only after its command
        pick = between(0, N - 1);
        if (pick < next && (write_of[pick] || sent[pick])) done[pick] = 1'b1;
      end
      book.forget(oldest_unsent(1'b1, next), oldest_unsent(1'b0, next));
      wrong = changed && no_order();
      checks++;
      if (told !== wrong) begin $error("ORDER_CHECK: said %b, expected %b", told, wrong); return; end
    end
  endfunction

  // Two lines A and B. The reads ask for A and then B, the writes for B and then A or the other way round. The commands are
  // W(A), R(B), R(A), W(B). Only with the writes in the order of the reads is there an order that suits all of them.
  function automatic bit four(bit b_first);
    order_check book = new();
    int wa = b_first ? 3 : 1, wb = b_first ? 1 : 3, ra = 2, rb = 4;
    four = book.put_before(1'b0, wa, ra);
    four |= book.put_before(1'b1, rb, wb);
  endfunction

  // The deadline ------------------------------------------------------------------------------------
  //
  // The reason starts in the cycle 100. The command stands in the cycle 100 + place, and the block retires the refresh up to
  // 3 cycles before. TRFC of the REFRESH before ends with the cycle 99 + rest.
  function automatic bit late(int place, int early, int rest, int cancel);
    deadline_check check = new();
    late = 1'b0;
    for (int cycle = 95; cycle < 200; cycle++)
      late |= check.step(cycle, cycle >= 100 && cycle <= 100 + place - early, cycle == 100 + cancel, cycle == 100 + place, longint'(99 + rest));
  endfunction

  initial begin
    int legal = 0, illegal = 0;
    bit wrong;
    for (int n = 0; n < 3000; n++) begin
      #1 order_round(wrong);
      if (wrong) illegal++; else legal++;
    end
    checks += 3;
    if (!four(1'b1)) $error("ORDER_CHECK: four commands without a common order pass");
    if (four(1'b0)) $error("ORDER_CHECK: four commands with a common order do not pass");
    if (legal < 300 || illegal < 300) $error("COVER: %0d rounds with an order, %0d without", legal, illegal);
    for (int rest = 0; rest < 30; rest += 7) for (int early = 0; early < 4; early++) for (int place = 4; place < 90; place++) begin
      checks++;
      if (late(place, early, rest, -1) !== (place >= 40 + rest)) $error("DEADLINE: a REFRESH in the cycle %0d, retired %0d before, with a rest of %0d", place + 1, early, rest);
    end
    for (int cancel = 1; cancel < 60; cancel++) begin
      checks++;
      if (late(95, 95 - cancel, 0, cancel) !== (cancel >= 40)) $error("DEADLINE: the reason goes in the cycle %0d", cancel + 1);
    end
    $display("ORDERS %0d with an order, %0d without", legal, illegal);
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
