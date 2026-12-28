// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The judgements of tb_ddr_mc that are easy to get wrong. tb_mc_checks tries them by themselves.
package mc_check_pkg;

  // The one order of section 5.5. The requests of each direction stand in the order of their numbers. What else is known
  // are pairs of a read and a write request: a response that came before an address, and two commands to one line. Every
  // pair by itself can be right while no order suits all of them.
  //
  // With two rows in a fixed order, no order is left exactly when a write i stands before a read j and a read k before a
  // write l, with j <= k and l <= i.
  class order_check;
    typedef struct {int first; int second;} pair_t;
    pair_t to_read[$];    // a write before a read
    pair_t to_write[$];   // a read before a write
    int    served[2][$];  // the reads and the writes that have their commands, in the order of their numbers

    // The request first stands before second, which is a write or a read. The result is 1 when this contradicts the rest.
    function bit put_before(bit second_is_write, int first, int second);
      put_before = 1'b0;
      if (second_is_write) begin
        foreach (to_read[n]) if (to_read[n].second <= first && second <= to_read[n].first) put_before = 1'b1;
        to_write.push_back('{first, second});
      end else begin
        foreach (to_write[n]) if (to_write[n].second <= first && second <= to_write[n].first) put_before = 1'b1;
        to_read.push_back('{first, second});
      end
    endfunction

    // The request gets its command. passed: how many younger ones of its direction have theirs already. Those of the other
    // direction that stand behind it may only be so many that limit holds (section 5.6). They are the last ones of a row in
    // a fixed order, so all but these have to stand before the request, and one pair says so. The result is 1 when no order
    // allows this.
    function bit serve(bit write, int number, int passed, int limit);
      int free = limit - passed, others = served[!write].size(), at;
      serve = free < 0;
      if (!serve && others > free) serve = put_before(write, served[!write][others - 1 - free], number);
      at = served[write].size();
      while (at > 0 && served[write][at - 1] > number) at--;
      served[write].insert(at, number);
      if (served[write].size() > limit + 1) void'(served[write].pop_front());
    endfunction

    // A later pair ends in a request that has no command yet or gets it now. So a pair that begins before all of these
    // requests of its direction cannot contradict a later one.
    function void forget(int oldest_write, int oldest_read);
      for (int n = to_read.size() - 1; n >= 0; n--) if (to_read[n].first < oldest_write) to_read.delete(n);
      for (int n = to_write.size() - 1; n >= 0; n--) if (to_write[n].first < oldest_read) to_write.delete(n);
    endfunction
  endclass

  // The debt of the block against the intervals and the REFRESH commands at the pins. With a REFRESH in the cycle c, the
  // first cycle with the lower debt is one of c - 3 to c (section 5.8). So a cycle is judged 3 cycles later.
  class debt_check;
    int debt_then[3], due_then[3], paid_then[3], paid = 0;
    bit sure_then[3];
    int was, least, most;

    function void clear();
      paid = 0;
      sure_then = '{default: 1'b0};
    endfunction

    // Called once in each cycle with its values. due: the intervals that had ended. sure: the numbers count in this cycle.
    // The result is 1 when the debt was wrong 3 cycles ago.
    function bit step(int debt, int due, bit refresh, bit sure);
      was   = debt_then[2];
      most  = due_then[2] - paid_then[1];           // less the commands up to that cycle
      least = due_then[2] - paid - 32'(refresh);    // and less those of the 3 cycles after it
      step  = sure_then[2] && (was > most || was < least);
      debt_then = '{debt, debt_then[0], debt_then[1]};
      due_then  = '{due, due_then[0], due_then[1]};
      paid_then = '{paid, paid_then[0], paid_then[1]};
      sure_then = '{sure, sure_then[0], sure_then[1]};
      paid += 32'(refresh);
    endfunction
  endclass

  // The requests that wait (section 1.4). Several processes count at the same edge, in an order that nobody knows. So a
  // cycle is judged at the edge after its last one, with the numbers as they were between the two edges.
  class waiting_count;
    int came = 0, went = 0;                         // the requests that began to wait, and those that got their command
    int came_by = 0, went_by = 0, went_earlier = 0;

    // Called between two edges
    function void settle();
      came_by      = came;
      went_earlier = went_by;
      went_by      = went;
    endfunction

    // Called at an edge: a request waited in the cycle that ended at the edge before. The cycles of its address, or its last
    // data, and of its command both belong to the time.
    function bit any();
      return came_by != went_earlier;
    endfunction
  endclass

  // A REFRESH that has to stand at the pins within 40 cycles (section 5.8). The block may retire it up to 3 cycles before
  // the command. So the deadline ends with the command, and not when the debt falls.
  class deadline_check;
    bit due = 1'b0;
    int by;                // the last cycle in time

    // Called once in each cycle. start: the reason for a REFRESH holds. cancel: the reason has gone without a REFRESH.
    // rest_until: the last cycle of TRFC after the REFRESH before. The result is 1 when the REFRESH is late.
    function bit step(int cycle, bit start, bit cancel, bit refresh, longint rest_until);
      step = due && cycle > by;
      if (step || cancel || refresh) due = 1'b0;
      if (start && !cancel && !refresh && !due) begin
        due = 1'b1;
        by  = 40 + (rest_until >= longint'(cycle) ? int'(rest_until) : cycle - 1);
      end
    endfunction
  endclass

  // The distances of section 5.7 that commands still ask for, by the kind of limit and the bank of the earlier command. A
  // command keeps the limit of its time, since software may change the registers once the block is idle. When it asks for
  // less than one before it still does, the longer obligation stays.
  class distances #(int KINDS = 1);
    longint from [KINDS][8];
    int     least [KINDS][8];

    function new();
      foreach (from[k, b]) begin from[k][b] = -1000000; least[k][b] = 0; end
    endfunction

    function void owe(int kind, int bank, longint slot, int limit);
      if (slot + longint'(limit) >= from[kind][bank] + longint'(least[kind][bank])) begin
        from[kind][bank]  = slot;
        least[kind][bank] = limit;
      end
    endfunction

    // How many slots of the distance are left, 0 when it is met exactly, and less when it is long over
    function longint left(int kind, int bank, longint slot);
      return from[kind][bank] + longint'(least[kind][bank]) - slot;
    endfunction
  endclass

  // After a PRECHARGE for a REFRESH, the REFRESH is the next command apart from more PRECHARGE commands (section 5.6). From
  // outside it is one for a REFRESH when it closes a row without a READ or WRITE, or when no request waits and the block is
  // enabled. All others may be for a request that waits, also when they close all banks while a refresh is due.
  class promise_check;
    bit due = 1'b0;

    function void precharge(bit unused_row, bit idle);
      if (unused_row || idle) due = 1'b1;
    endfunction

    // Any other command. The result is 1 when the REFRESH had to come first.
    function bit other(bit refresh);
      other = due && !refresh;
      due   = 1'b0;
    endfunction

    // The commands of a cycle in the order of their phases. Whether a request waited in this cycle shows only after its last
    // edge, when the bench knows every address and all data that came with it.
    typedef struct packed {bit precharge; bit unused_row; bit enable; bit refresh;} seen_t;
    seen_t seen [$];

    function void saw(bit precharge, bit unused_row, bit enable, bit refresh);
      seen.push_back('{precharge, unused_row, enable, refresh});
    endfunction

    // Called between two edges with waiting_count.any() of the cycle that has ended. The result is the number of commands
    // before which the REFRESH had to come.
    function int judge(bit waited);
      judge = 0;
      foreach (seen[n]) begin
        if (seen[n].precharge) precharge(seen[n].unused_row, seen[n].enable && !waited);
        else if (other(seen[n].refresh)) judge++;
      end
      seen.delete();
    endfunction
  endclass
endpackage
