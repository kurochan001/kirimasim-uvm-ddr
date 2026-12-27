// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Two judgements of tb_ddr_mc that are easy to get wrong. tb_mc_checks tries them by themselves.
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

    // A later pair ends in a request that has no command yet or gets it now. So a pair that begins before all of these
    // requests of its direction cannot contradict a later one.
    function void forget(int oldest_write, int oldest_read);
      for (int n = to_read.size() - 1; n >= 0; n--) if (to_read[n].first < oldest_write) to_read.delete(n);
      for (int n = to_write.size() - 1; n >= 0; n--) if (to_write[n].first < oldest_read) to_write.delete(n);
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
endpackage
