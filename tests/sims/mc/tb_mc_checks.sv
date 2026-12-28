// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The judgements of mc_check_pkg by themselves: the order of the requests and the limit on passes against a search for an
// order, the debt and the deadline of a REFRESH in every place around their ends, and the requests that wait with the
// processes of an edge in both orders.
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

  // The same question with the limit on passes, by looking for one order. The requests of each direction stand in a fixed row, so
  // an order is a way through a grid: the next one is a write or a read. A request fits behind so many of its own direction and so
  // many of the other one when stands allows it, and when at most limit of those that had their command before it come later.
  int command_no [N];   // when a request got its command, -1 without one
  function automatic bit fits(int request, bit put [N], int limit);
    int passes = 0;
    for (int n = 0; n < N; n++) if (n != request) begin
      if (stands[n][request] && !put[n]) return 1'b0;
      if (stands[request][n] && put[n]) return 1'b0;
      if (command_no[request] >= 0 && command_no[n] >= 0 && command_no[n] < command_no[request] && !put[n]) passes++;
    end
    return passes <= limit;
  endfunction
  function automatic bit any_order(int limit);
    int row [2][$];
    bit reach [N+1][N+1], put [N];
    for (int n = 0; n < N; n++) row[write_of[n]].push_back(n);
    reach[0][0] = 1'b1;
    for (int r = 0; r <= row[0].size(); r++) for (int w = 0; w <= row[1].size(); w++) if (reach[r][w]) begin
      put = '{default: 1'b0};
      for (int k = 0; k < r; k++) put[row[0][k]] = 1'b1;
      for (int k = 0; k < w; k++) put[row[1][k]] = 1'b1;
      if (r < row[0].size() && fits(row[0][r], put, limit)) reach[r+1][w] = 1'b1;
      if (w < row[1].size() && fits(row[1][w], put, limit)) reach[r][w+1] = 1'b1;
    end
    return reach[row[0].size()][row[1].size()];
  endfunction

  function automatic int oldest_unsent(bit write, int next);
    for (int n = 0; n < next; n++) if (write_of[n] == write && !sent[n]) return n;
    return next;
  endfunction

  // With the limit N nobody passes too often
  function automatic void order_round(int limit, output bit wrong, output bit by_passes);
    order_check book = new();
    int next = 0, left = N, lines = between(1, 3), last [2];
    bit told, changed;
    wrong = 1'b0;
    by_passes = 1'b0;
    command_no = '{default: -1};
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
        if (limit < N && between(0, 1) != 0) pick = oldest_unsent(1'($urandom), next);     // few passes, or no round is right
        if (pick < next && !sent[pick]) begin
          bit free = 1'b1;
          int newest = -1, passed = 0;
          for (int n = 0; n < pick; n++) if (!sent[n] && write_of[n] == write_of[pick] && line_of[n] == line_of[pick]) free = 1'b0;
          if (free) begin
            for (int n = 0; n < next; n++) if (sent[n] && write_of[n] != write_of[pick] && line_of[n] == line_of[pick]) begin stands[n][pick] = 1'b1; newest = n; changed = 1'b1; end
            for (int n = pick + 1; n < next; n++) if (sent[n] && write_of[n] == write_of[pick]) passed++;
            command_no[pick] = N - left;
            left--;
            if (newest >= 0) told = book.put_before(write_of[pick], newest, pick);
            told |= book.serve(write_of[pick], pick, passed, limit);
            sent[pick] = 1'b1;
            changed = 1'b1;
          end
        end
      end else begin                                         // a response: of a read only after its command
        pick = between(0, N - 1);
        if (pick < next && (write_of[pick] || sent[pick])) done[pick] = 1'b1;
      end
      book.forget(oldest_unsent(1'b1, next), oldest_unsent(1'b0, next));
      if (changed) begin
        wrong = !any_order(limit);
        by_passes = wrong && !no_order();
        if (limit == N) begin
          checks++;
          if (wrong !== no_order()) begin $error("BENCH: the two searches for an order differ"); return; end
        end
      end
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

  // Two requests to different lines, where the younger one passes. The write 0 has its response before the address of the
  // read 1 comes, or in the same cycle, which leaves the order open.
  function automatic bit read_passes(bit earlier, int limit);
    order_check book = new();
    read_passes = 1'b0;
    if (earlier) read_passes |= book.put_before(1'b0, 0, 1);
    read_passes |= book.serve(1'b0, 1, 0, limit);
    read_passes |= book.serve(1'b1, 0, 0, limit);
  endfunction
  // The read 1 passes the read 0 and ends. Then the write 2 comes and passes the read 0 too.
  function automatic bit write_passes(bit earlier, int limit);
    order_check book = new();
    write_passes = book.serve(1'b0, 1, 0, limit);
    if (earlier) write_passes |= book.put_before(1'b1, 1, 2);
    write_passes |= book.serve(1'b1, 2, 0, limit);
    write_passes |= book.serve(1'b0, 0, 1, limit);
  endfunction

  // The debt ----------------------------------------------------------------------------------------
  //
  // One interval ends just before the cycle 10 and another one just before the cycle second. The REFRESH stands in the cycle 40,
  // and the debt counts it from the cycle from on.
  function automatic bit debt_wrong(int from, int second);
    debt_check check = new();
    debt_wrong = 1'b0;
    for (int cycle = 1; cycle < 60; cycle++) begin
      int due = 32'(cycle >= 10) + 32'(cycle >= second);
      debt_wrong |= check.step(due - 32'(cycle >= from), due, cycle == 40, 1'b1);
    end
  endfunction

  // The requests that wait --------------------------------------------------------------------------
  //
  // A request comes in the cycle first and has its command in the cycle last. The process that counts runs before or after the
  // one that asks. The debt is there from the cycle 100 on, and no REFRESH comes.
  function automatic void wait_round(int first, int last, bit counts_first, bit deadline);
    waiting_count waits = new();
    deadline_check check = new();
    bit told = 1'b0;
    for (int cycle = 90; cycle <= 141; cycle++) begin          // the edge at the end of the cycle
      if (counts_first) begin waits.came += 32'(cycle == first); waits.went += 32'(cycle == last); end
      if (cycle > 90) begin
        checks++;
        if (waits.any() !== (cycle - 1 >= first && cycle - 1 <= last)) $error("WAITS: %b in the cycle %0d of a request from %0d to %0d", waits.any(), cycle - 1, first, last);
        told |= check.step(cycle - 1, cycle - 1 >= 100, waits.any(), 1'b0, 0);
      end
      if (!counts_first) begin waits.came += 32'(cycle == first); waits.went += 32'(cycle == last); end
      waits.settle();
    end
    checks++;
    if (told !== deadline) $error("WAITS: a request from %0d to %0d, late is %b", first, last, told);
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

  // The distances ------------------------------------------------------------------------------------
  //
  // Random commands of two kinds and all banks, each with a limit of its own. What is left has to be what the longest of all
  // the obligations leaves. overlaps counts the cases in which it is not the one of the last command.
  int overlaps = 0;
  function automatic void distance_round();
    distances #(2) owed = new();
    longint ends [2][8], newest [2][8];
    foreach (ends[k, b]) begin ends[k][b] = -1000000; newest[k][b] = -1000000; end
    for (int slot = 0; slot < 200; slot += $urandom_range(9, 1)) begin
      int k = $urandom_range(1), b = $urandom_range(7), limit = $urandom_range(1) == 1 ? $urandom_range(10, 4) : $urandom_range(63, 4);
      foreach (ends[q, c]) begin
        checks++;
        if (owed.left(q, c, longint'(slot)) != ends[q][c] - longint'(slot)) $error("DISTANCE: %0d left in the slot %0d, expected %0d", owed.left(q, c, longint'(slot)), slot, ends[q][c] - longint'(slot));
        if (ends[q][c] > longint'(slot) && ends[q][c] != newest[q][c]) overlaps++;
      end
      owed.owe(k, b, longint'(slot), limit);
      newest[k][b] = longint'(slot + limit);
      if (newest[k][b] > ends[k][b]) ends[k][b] = newest[k][b];
    end
  endfunction

  // The REFRESH that has to follow -------------------------------------------------------------------
  //
  // The letters are commands: U closes a row without a READ or WRITE, I comes while no request waits, C is for a request in
  // the way of another row, R is a REFRESH, and A anything else. The result is 1 when the REFRESH had to come first.
  function automatic bit promise_wrong(string commands);
    promise_check check = new();
    promise_wrong = 1'b0;
    foreach (commands[n]) case (commands[n])
      "U": check.precharge(1'b1, 1'b0);
      "I": check.precharge(1'b0, 1'b1);
      "C": check.precharge(1'b0, 1'b0);
      default: promise_wrong |= check.other(commands[n] == "R");
    endcase
  endfunction

  // The same with the requests at the edges. A READ ends the last request in the cycle 10. A PRECHARGE of the used row follows,
  // and the ACTIVATE for a new request in the cycle 20. It is legal when the new request came no later than the PRECHARGE.
  // first says which of two processes runs first at an edge.
  function automatic bit promise_timeline(int pre_at, int new_at, bit first);
    promise_check check = new();
    waiting_count waits = new();
    promise_timeline = 1'b0;
    waits.came = 1;
    for (int cycle = 5; cycle < 25; cycle++) begin
      for (int process = 0; process < 2; process++) begin
        if (1'(process) == first && cycle == new_at) waits.came++;
        if (1'(process) != first) begin
          if (cycle == 10 || cycle == 21) begin check.saw(1'b0, 1'b0, 1'b1, 1'b0); waits.went++; end
          if (cycle == 20) check.saw(1'b0, 1'b0, 1'b1, 1'b0);
          if (cycle == pre_at) check.saw(1'b1, 1'b0, 1'b1, 1'b0);
        end
      end
      waits.settle();
      if (check.judge(waits.any()) != 0) promise_timeline = 1'b1;
    end
  endfunction

  initial begin
    int legal = 0, illegal = 0, legal_limit = 0, passes = 0;
    bit wrong, by_passes;
    for (int n = 0; n < 3000; n++) begin
      #1 order_round(N, wrong, by_passes);
      if (wrong) illegal++; else legal++;
    end
    for (int n = 0; n < 3000; n++) begin
      #1 order_round(n % 3, wrong, by_passes);
      if (!wrong) legal_limit++;
      if (by_passes) passes++;
    end
    checks += 4;
    if (legal_limit < 300 || passes < 300) $error("COVER: %0d rounds keep a limit on passes, %0d break it alone", legal_limit, passes);
    for (int limit = 0; limit < 3; limit++) for (int earlier = 0; earlier < 2; earlier++) begin
      checks += 2;
      if (read_passes(1'(earlier), limit) !== (earlier == 1 && limit < 1)) $error("ORDER_CHECK: a read passes a write, with the limit %0d", limit);
      if (write_passes(1'(earlier), limit) !== (limit < 1 + earlier)) $error("ORDER_CHECK: a write passes a read, with the limit %0d", limit);
    end
    for (int from = 34; from < 46; from++) for (int second = 34; second < 50; second++) begin
      checks++;
      if (debt_wrong(from, second) !== !(from inside {[37:40]})) $error("DEBT_CHECK: the debt falls in the cycle %0d, an interval ends before %0d", from, second);
    end
    for (int order = 0; order < 2; order++) begin
      wait_round(139, 145, 1'(order), 1'b0);    // it comes in the last of the 40 cycles
      wait_round(140, 145, 1'(order), 1'b1);    // and one cycle later
      wait_round(95, 100, 1'(order), 1'b0);     // its command stands in the first cycle of the debt
      wait_round(95, 99, 1'(order), 1'b1);
      wait_round(120, 120, 1'(order), 1'b0);    // both in one cycle
    end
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
    repeat (300) distance_round();
    checks++;
    if (overlaps < 300) $error("COVER: only %0d cases of a longer obligation before the last one", overlaps);
    begin
      string legal_ones [$] = '{"CA", "CCAAA", "UR", "URA", "UCCR", "IR", "ICR", "CR", "CURA", "RA", "UUIRCA"}, wrong_ones [$] = '{"UA", "IA", "UCA", "CUA", "ICA", "URIA", "CAUA"};
      foreach (legal_ones[n]) begin checks++; if (promise_wrong(legal_ones[n])) $error("PROMISE: %s does not pass", legal_ones[n]); end
      foreach (wrong_ones[n]) begin checks++; if (!promise_wrong(wrong_ones[n])) $error("PROMISE: %s passes", wrong_ones[n]); end
    end
    for (int pre_at = 10; pre_at < 16; pre_at++) for (int new_at = 6; new_at < 19; new_at++) for (int first = 0; first < 2; first++) begin
      checks++;
      if (promise_timeline(pre_at, new_at, 1'(first)) !== (pre_at > 10 && new_at > pre_at)) $error("PROMISE: a PRECHARGE in the cycle %0d, a new request in %0d", pre_at, new_at);
    end
    // A disable ends no such duty (Q-38). The first command of the block after it decides, however late it comes.
    for (int later = 0; later < 200; later += 40) for (int refresh = 0; refresh < 2; refresh++) begin
      promise_check check = new();
      check.saw(1'b1, 1'b0, 1'b1, 1'b0);
      wrong = check.judge(1'b0) != 0;
      repeat (later) if (check.judge(1'b0) != 0) wrong = 1'b1;
      checks++;
      if (wrong) $error("PROMISE: a report without a command");
      check.saw(1'b0, 1'b0, 1'b1, 1'(refresh));
      checks++;
      if (check.judge(1'b1) != 1 - refresh) $error("PROMISE: a command %0d cycles after the PRECHARGE, a REFRESH: %0d", later, refresh);
    end
    $display("ORDERS %0d with an order, %0d without", legal, illegal);
    $display("PASSES %0d keep the limit, %0d break it alone", legal_limit, passes);
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
