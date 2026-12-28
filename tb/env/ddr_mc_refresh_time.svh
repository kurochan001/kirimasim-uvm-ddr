// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// When a REFRESH has to come (section 5.8). A refresh is urgent while the debt is greater than REFRESH.POSTPONE. The block then
// sends no ACTIVATE, READ or WRITE from the third cycle on, and a REFRESH comes within 40 cycles. It also comes within 40 cycles
// when the debt is not 0 and no request waits. Within TRFC of a REFRESH the 40 cycles begin at the end of this time.
//
// Only a REFRESH makes the debt smaller, so a deadline stands until one comes. This keeps the check exact although the unit may
// retire up to 3 cycles before its command. The debt is known as a set of values, and the check uses what holds for all of them.
class ddr_mc_refresh_time;
  localparam int WITHIN = 160;     // 40 cycles in slots

  protected int urgent_from = -1, idle_from = -1;      // the first cycle of the state, or -1
  protected int free_slot;                             // the first slot after TRFC of the last REFRESH
  protected bit told;

  // For the report and for the goals of tests: how often each deadline ended with a REFRESH, and the longest time in slots
  int urgent_times, idle_times, longest_urgent = -1, longest_idle = -1;

  function void clear();
    urgent_from = -1; idle_from = -1; free_slot = 0; told = 1'b0;
  endfunction

  // Once in each cycle, before its commands. `urgent` and `owed` hold for sure
  function void step(int cycle, bit urgent, bit owed, bit waits);
    if (urgent && urgent_from < 0) urgent_from = cycle;
    if (waits) idle_from = -1;
    else if (owed && idle_from < 0) idle_from = cycle;
  endfunction

  protected function int since(int from);
    return 4 * from > free_slot ? 4 * from : free_slot;
  endfunction

  // An ACTIVATE, READ or WRITE in `cycle`, while the refresh is urgent for sure
  function bit too_late_to_serve(int cycle);
    return urgent_from >= 0 && cycle >= urgent_from + 2;
  endfunction

  // A REFRESH in `slot`. The result is empty when it is in time
  function string refresh(int slot, int trfc);
    refresh = "";
    if (urgent_from >= 0) begin
      if (slot - since(urgent_from) > longest_urgent) longest_urgent = slot - since(urgent_from);
      urgent_times++;
    end
    if (idle_from >= 0) begin
      if (slot - since(idle_from) > longest_idle) longest_idle = slot - since(idle_from);
      idle_times++;
    end
    if (!told) refresh = overdue(slot);
    urgent_from = -1; idle_from = -1; told = 1'b0;
    free_slot = slot + trfc;
  endfunction

  // At the end of a cycle without a REFRESH
  function string missing(int cycle);
    missing = "";
    if (told) return "";
    missing = overdue(4 * cycle + 3);
    if (missing != "") told = 1'b1;
  endfunction

  protected function string overdue(int slot);
    if (urgent_from >= 0 && slot >= since(urgent_from) + WITHIN)
      return $sformatf("the refresh is urgent since cycle %0d", urgent_from);
    if (idle_from >= 0 && slot >= since(idle_from) + WITHIN)
      return $sformatf("a refresh is due and no request waits since cycle %0d", idle_from);
    return "";
  endfunction
endclass
