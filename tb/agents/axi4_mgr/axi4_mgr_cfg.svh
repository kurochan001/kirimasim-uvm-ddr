// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The settings of the agent. A test may change those below checks_on while it runs. With the values below the manager is as
// fast as the bus allows: RREADY and BREADY are 1, and write data comes in each cycle.
class axi4_mgr_cfg extends uvm_object;
  virtual axi4_if         vif;
  // Read once, in the build phase
  uvm_active_passive_enum is_active = UVM_ACTIVE;
  bit                     coverage_on = 1'b1;
  bit                     checks_on = 1'b1;      // the assertions of the interface and the checks of the monitor

  // The most bursts that the driver holds at a time, from the sequence to the end of the burst
  rand int unsigned max_reads = 16, max_writes = 16;
  // Percent of the cycles without a new beat of write data, or with a READY at 0
  rand int unsigned w_stall, r_stall, b_stall;
  // RREADY and BREADY wait for the VALID of their channel
  rand bit          ready_after_valid;
  // So many cycles without a handshake on any channel, while a burst is open, are an error. The driver then gives up
  // every burst. What it offers stays until it is taken, because a manager must not take back a VALID, and nothing new
  // follows until the next reset. 0 waits for ever
  int unsigned      max_silence = 20000;

  constraint c_open  { max_reads inside {[1:32]}; max_writes inside {[1:32]}; }
  constraint c_stall { w_stall <= 80; r_stall <= 80; b_stall <= 80; }

  `uvm_object_utils(axi4_mgr_cfg)

  function new(string name = "axi4_mgr_cfg");
    super.new(name);
  endfunction
endclass
