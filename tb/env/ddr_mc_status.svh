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
  bit maybe;                       // perhaps there was no such event
  bit [15:0] tag;
endclass

// Keep the possible states of the three bits together. Each event sets its bit once, either now or later. The two choices
// can show the same value now but different ones after W1C, even for two errors on the same edge (sections 4.1 and 5.9).
class ddr_mc_interrupts;
  localparam int AXI_ERR = 0, REF_LATE = 1, IDLE = 2;
  bit [2:0] must, may;
  typedef struct packed {
    bit [2:0]  value;
    bit [15:0] fired;              // events already counted and still inside their time window
  } state_t;
  protected state_t states[$];
  protected ddr_mc_int_event events[$];
  protected bit [15:0] used;

  function ddr_mc_int_event add(int which, int first, int last, bit maybe = 1'b0);
    ddr_mc_int_event e = new;
    e.which = which; e.first = first; e.last = last; e.maybe = maybe;
    // Up to two refused addresses per cycle with a two-cycle window, plus REF_LATE and IDLE.
    if (used == '1) `uvm_fatal("SCB_EVENTS", "too many interrupt events are open")
    e.tag = ~used & (used + 16'd1);
    used |= e.tag;
    events.push_back(e);
    return e;
  endfunction

  protected function void summarize();
    must = '1; may = '0;
    foreach (states[n]) begin must &= states[n].value; may |= states[n].value; end
  endfunction

  function void step(int cycle);
    if (events.size() == 0) return;
    for (int n = events.size() - 1; n >= 0; n--) begin
      ddr_mc_int_event e = events[n];
      bit              last = cycle >= e.last;
      bit              possible[state_t];
      if (cycle < e.first) continue;
      foreach (states[k]) begin
        state_t s = states[k];
        bit fired = (s.fired & e.tag) != 0;
        if (last) s.fired &= ~e.tag;
        if (fired || !last || e.maybe) possible[s] = 1'b1;
        if (!fired) begin
          s.value[e.which] = 1'b1;
          if (!last) s.fired |= e.tag;
          possible[s] = 1'b1;
        end
      end
      states.delete();
      foreach (possible[s]) states.push_back(s);
      if (last) begin used &= ~e.tag; events.delete(n); end
    end
    summarize();
  endfunction

  // Events that first set their bit on this edge are applied by the next step, after the clear.
  function void cleared(bit [2:0] bits, int cycle);
    foreach (states[n]) states[n].value &= ~bits;
    summarize();
  endfunction

  // An APB read observes one bit at a time. irq observes all enabled bits together.
  protected function bit observe(bit [2:0] mask, bit high);
    state_t kept[$];
    if ((may & mask) == 0) return !high;
    if ((must & mask) != 0) return high;
    foreach (states[n]) if (((states[n].value & mask) != 0) == high) kept.push_back(states[n]);
    if (kept.size() == 0) return 1'b0;
    states = kept;
    summarize();
    return 1'b1;
  endfunction

  function bit seen(int which, bit value, int cycle);
    return observe(3'b1 << which, value);
  endfunction

  function bit irq_seen(bit irq, bit [2:0] enable, int cycle);
    return observe(enable, irq);
  endfunction

  function void clear();
    must = '0; may = '0; used = '0;
    events.delete(); states.delete(); states.push_back('0);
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

// A counter of commands (section 5.10). `least` and `most` say how many commands the block has counted since the reset, a number
// that never falls. The register shows how many of them came after the last clear. The number at this clear is known as a range, too,
// and each read makes it smaller. So a later read has to fit the ones before it: a counter goes back only at a clear, and what it has
// shown before a clear is gone after it.
class ddr_mc_count;
  longint low, high;               // what the last read could show
  longint last;                    // what the register has shown since the clear

  protected longint zero_least, zero_most;             // the number at the clear

  // The register was read. Returns 0 when it cannot have this value. It wraps at 2^32
  function bit seen(bit [31:0] value, longint least, longint most);
    longint    count;
    bit [31:0] above;              // a variable of its own: kirimasim 0.7.4 computes a cast of this difference with 64 bits
    low = least - zero_most; high = most - zero_least;
    if (low < last) low = last;
    above = value - low[31:0];
    count = low + longint'(above);                     // the first number from `low` on that shows this value
    if (count > high) return 1'b0;
    last = count;
    if (least - count > zero_least) zero_least = least - count;
    if (most - count < zero_most) zero_most = most - count;
    return 1'b1;
  endfunction

  // The register is 0 now, and at this moment the block has counted `least` to `most` commands
  function void clear(longint least, longint most);
    zero_least = least > zero_least + last ? least : zero_least + last;
    zero_most = most;
    last = 0;
  endfunction

  function void reset();
    zero_least = 0; zero_most = 0; last = 0;
  endfunction

  // A test has set the register, and the block has counted `total` commands
  function void set(bit [31:0] value, longint total);
    last = longint'(value); zero_least = total - last; zero_most = zero_least;
  endfunction
endclass

// STAT_CYCLES between two bounds, both modulo 2^32. A read shows the exact count of this cycle, so both start again from there
class ddr_mc_cycle_count;
  bit [31:0] least, most;

  function bit seen(bit [31:0] value);
    if (value - least > most - least) return 1'b0;
    least = value; most = value;
    return 1'b1;
  endfunction

  function void clear();
    least = 0; most = 0;
  endfunction

  function void set(bit [31:0] value);
    least = value; most = value;
  endfunction
endclass
