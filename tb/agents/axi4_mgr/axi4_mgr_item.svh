// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// One burst. A sequence fills in the request, and the driver the answer. finish_item() returns when the driver has taken
// the burst, which may be long before its end: wait_end() waits for the answer. So a sequence can have many bursts open.
// Nothing here is randomized: a burst costs no solver call. choose_data() fills a write with random bytes.
class axi4_mgr_item extends uvm_sequence_item;
  bit          write;
  burst_t      at;                    // ID, address, length, size and type
  bit [3:0]    cache;
  bit [2:0]    prot;
  data_t       data[];                // one for each beat: of a write from the sequence, of a read from the bus. An unknown bit
                                      //   of the bus is a 0 here: the interface and the monitor report it
  strb_t       strb[];                // of a write, one for each beat
  // Cycles before the VALID of the address and of the first write data, once the bursts before it have sent theirs. Both
  // count alone: a manager must not make one channel wait for the READY of another.
  int unsigned address_wait, data_wait;

  // The answer
  bit [1:0]    resp[];                // of a read one for each beat, of a write one
  bit          done;                  // the burst has ended, in one of three ways: with its answer, or
  bit          was_reset;             //   a reset ended it, or
  bit          timed_out;             //   the bus stood still for too long
  int unsigned valid_cycle, address_cycle, first_cycle, last_cycle, end_cycle;   // as in axi4_mem_item

  `uvm_object_utils(axi4_mgr_item)

  function new(string name = "axi4_mgr_item");
    super.new(name);
  endfunction

  // The request. It takes every value, so that a test can also send what the protocol forbids.
  function void set(bit write, int unsigned id, addr_t addr, int unsigned beats, int unsigned size = $clog2(BYTES), bit [1:0] burst = INCR);
    this.write = write;
    at = '{id_t'(id), addr, 8'(beats - 1), 3'(size), burst};
  endfunction

  // Random bytes, with a strobe at each byte that the burst covers, but for `holes` percent of them
  function void choose_data(int unsigned holes = 0);
    data = new[beats()]; strb = new[beats()];
    foreach (data[n]) begin
      data[n] = {$urandom, $urandom};
      strb[n] = beat_lanes(at, n);
      for (int k = 0; k < BYTES; k++) if (holes != 0 && $urandom_range(99) < holes) strb[n][k] = 1'b0;
    end
  endfunction

  function int beats();
    return int'(at.len) + 1;
  endfunction

  // The burst ended with an answer whose values can be used
  function bit completed();
    return done && !was_reset && !timed_out;
  endfunction

  function bit [1:0] worst();
    worst = OKAY;
    foreach (resp[n]) if (resp[n] > worst) worst = resp[n];
  endfunction

  task wait_end();
    wait (done);
  endtask

  virtual function string convert2string();
    return $sformatf("%0s id %0d address %h beats %0d size %0d type %0d%0s", write ? "write" : "read", at.id, at.addr, beats(), 1 << at.size, at.burst,
      was_reset ? ", ended by a reset" : timed_out ? ", given up" : done ? $sformatf(", response %0d", worst()) : ", open");
  endfunction
endclass
