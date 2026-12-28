// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// What the specification says about the state that only registers and irq show. It often leaves some cycles open, so each
// value here is a range: what must be true in this cycle, and what may be. A register that has been read, and irq, make the
// range smaller. A design that contradicts itself is so found, even inside the range.

// The refresh debt (section 5.8) as a set of values, one bit for each of 0 to 9. With a REFRESH in cycle c, the first
// cycle with the lower value is one of c - 3 to c. `paid` has the values with this unit retired already.
class ddr_mc_debt;
  bit [9:0] open = 10'h1, paid;
  bit       window;                // a REFRESH is near: its unit is retired in one of these cycles
  int       window_end;            // the first cycle in which it is certainly retired
  bit       became_9, became_9_for_sure;

  function bit [9:0] values();
    return open | paid;
  endfunction

  function bit none();
    return values() == 10'h1;
  endfunction

  function int least();
    bit [9:0] all = values();
    for (int n = 0; n < 10; n++) if (all[n]) return n;
    return 0;
  endfunction

  protected static function bit [9:0] ticked(bit [9:0] set);
    return {set[9] | set[8], set[7:0], 1'b0};          // it saturates at 9
  endfunction

  // From the cycle before to `cycle`. An interval has ended between them (tick), or perhaps (maybe). `refresh` says that a
  // REFRESH of the block stands at the PHY interface 3 cycles from now. Returns 0 for a REFRESH without a debt.
  function bit step(int cycle, bit tick, bit maybe, bit refresh);
    bit [9:0] old = values(), next_open = '0, next_paid = '0;
    step = 1'b1;
    if (refresh) begin
      if (window) open = paid != 0 ? paid : open;      // two REFRESH commands so close break TRFC, which others report
      paid = '0; window = 1'b1; window_end = cycle + 3;
    end
    for (int t = 0; t < 2; t++) begin
      if (t == 0 && tick && !maybe) continue;
      if (t == 1 && !tick) continue;
      next_open |= t ? ticked(open) : open;
      next_paid |= t ? ticked(paid) : paid;
      if (window) next_paid |= t ? open : {1'b0, open[9:1]};      // a unit retires on this edge
    end
    if (window && cycle >= window_end) begin
      next_open = next_paid; next_paid = '0; window = 1'b0;
      if (next_open == 0) begin step = 1'b0; next_open = 10'h1; end
    end
    open = next_open; paid = next_paid;
    became_9 = values()[9] && old[8] && tick;
    became_9_for_sure = values() == 10'h200 && !old[9];
  endfunction

  // STATUS.REF_DEBT was read. Returns 0 when it cannot have this value.
  function bit seen(bit [3:0] value);
    if (value > 9 || !values()[value]) return 1'b0;
    open &= 10'h1 << value; paid &= 10'h1 << value;
    return 1'b1;
  endfunction

  function void clear();
    open = 10'h1; paid = '0; window = 1'b0; became_9 = 1'b0; became_9_for_sure = 1'b0;
  endfunction
endclass

// An event that sets a bit of INT_STATUS. The bit shows it for the first time in one of the cycles first to last.
class ddr_mc_int_event;
  int which, first, last;
  bit maybe;                       // perhaps there was no such event, or a clear has taken it away
endclass

class ddr_mc_interrupts;
  localparam int AXI_ERR = 0, REF_LATE = 1, IDLE = 2;
  bit [2:0]        must, may;      // INT_STATUS in this cycle
  ddr_mc_int_event events[$];

  function ddr_mc_int_event add(int which, int first, int last, bit maybe = 1'b0);
    ddr_mc_int_event e = new;
    e.which = which; e.first = first; e.last = last; e.maybe = maybe;
    events.push_back(e);
    return e;
  endfunction

  // The state in `cycle`. Call it when all events that can show there are known.
  function void step(int cycle);
    for (int n = events.size() - 1; n >= 0; n--)
      if (cycle >= events[n].first) begin
        may[events[n].which] = 1'b1;
        if (cycle >= events[n].last) begin
          if (!events[n].maybe) must[events[n].which] = 1'b1;
          events.delete(n);
        end
      end
  endfunction

  // A write of 1 takes effect at the edge that ends `cycle`. An event at the same edge wins (section 4.1).
  function void cleared(bit [2:0] bits, int cycle);
    must &= ~bits; may &= ~bits;
    foreach (events[n]) if (bits[events[n].which] && events[n].first <= cycle) events[n].maybe = 1'b1;
  endfunction

  // The bit was seen in `cycle`. Returns 0 when it cannot have this value.
  function bit seen(int which, bit value, int cycle);
    if (value ? !may[which] : must[which]) return 1'b0;
    must[which] = value; may[which] = value;
    if (!value)
      for (int n = events.size() - 1; n >= 0; n--)
        if (events[n].which == which && events[n].first <= cycle) begin
          events[n].first = cycle + 1;
          if (events[n].last <= cycle) events.delete(n);
        end
    return 1'b1;
  endfunction

  // irq is 1 exactly when a bit is 1 together with its enable (section 5.9)
  function bit irq_seen(bit irq, bit [2:0] enable, int cycle);
    if (!irq) begin
      if ((must & enable) != 0) return 1'b0;
      for (int b = 0; b < 3; b++) if (enable[b] && may[b]) void'(seen(b, 1'b0, cycle));
    end else begin
      if ((may & enable) == 0) return 1'b0;
      for (int b = 0; b < 3; b++) if ((may & enable) == (3'b1 << b)) must[b] = 1'b1;
    end
    return 1'b1;
  endfunction

  function void clear();
    must = '0; may = '0; events.delete();
  endfunction
endclass

// The error log (section 6.3), which changes at known edges
class ddr_mc_error_log;
  bit        valid, overflow, write;
  bit [1:0]  resp;
  bit [3:0]  id;
  bit [31:0] addr;

  // The events of one edge: the write of 1 to VALID or OVERFLOW, the error of a read, the error of a write
  function void step(bit clear_valid, bit clear_overflow, bit read_error, burst_t r, bit [1:0] r_resp, bit write_error, burst_t w, bit [1:0] w_resp);
    bit full = valid && !clear_valid, lost = 1'b0;
    if (clear_overflow) overflow = 1'b0;
    if (clear_valid) valid = 1'b0;
    if (read_error) begin
      if (full) lost = 1'b1; else begin take(1'b0, r, r_resp); full = 1'b1; end
    end
    if (write_error) begin
      if (full) lost = 1'b1; else take(1'b1, w, w_resp);
    end
    if (lost) overflow = 1'b1;
  endfunction

  protected function void take(bit write, burst_t at, bit [1:0] resp);
    valid = 1'b1; this.write = write; this.resp = resp; id = at.id; addr = at.addr;
  endfunction

  function bit [31:0] info();
    return {16'h0, id, 2'b00, resp, 3'b000, write, 2'b00, overflow, valid};
  endfunction

  function void clear();
    valid = 0; overflow = 0; write = 0; resp = 0; id = 0; addr = 0;
  endfunction
endclass

// A statistics counter (section 5.10) between two bounds, both modulo 2^32
class ddr_mc_counter;
  bit [31:0] least, most;

  function bit fits(bit [31:0] value);
    return value - least <= most - least;
  endfunction
endclass
