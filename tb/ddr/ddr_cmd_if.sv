// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The stream between a monitor (dfi_mon or pin_mon) and its readers: every slot in order, and the commands alone.
//
// A cycle of clk brings four slots at one time, so an event with one struct would lose three of them. The monitor therefore
// writes into a ring and counts, and each reader keeps the number of what it has read. Any number of modules and classes
// can read by themselves:
//
//   int unsigned seen = 0;  slot_t s;
//   forever begin cmds.next_command(seen, s); ... end      // cmds: the interface, or a virtual interface
interface ddr_cmd_if;
  timeunit 1ns; timeprecision 1ps;
  import ddr_pkg::*;
  import ddr_rules_pkg::*;

  localparam int DEPTH = 16;
  slot_t       slots[DEPTH], commands[DEPTH];
  int unsigned slot_count = 0, command_count = 0;

  // What a slot cannot say, because these pins may change while the clock of the DRAM stands still
  logic   reset_now = 1'bx, cke_now = 1'bx;
  longint reset_changed = -1, cke_changed = -1;
  longint reset_fell = -1; // when RESET_n fell last. The clock may stand still until it has risen again
  longint first_fall = 0;  // when it fell first since the last slot, 0 for never. The next slot takes this time along: it ends what the DRAM keeps
  longint low_ps = 0;      // when RESET_n rose last: how long RESET_n and CKE had both been 0
  longint high_ps = 0;     // when CKE rose last: how long RESET_n had been 1
  longint ck_ps = 0;       // how long CK has been regular, up to its last rising edge, and in how many clocks
  int     ck_clocks = 0;

  // The row that is open in each bank, X for none. With it a reader has the whole address of a READ or WRITE in one slot
  logic [15:0] rows[8];

  function automatic void put(slot_t s);
    if (s.cmd inside {READ, WRITE}) s.row = rows[s.bank];
    if (s.cmd == ACTIVATE) rows[s.bank] = s.row;
    if (s.cmd == PRECHARGE) rows[s.bank] = 'x;
    if (s.cmd == PRECHARGE_ALL || s.reset_n === 1'b0) foreach (rows[b]) rows[b] = 'x;
    s.reset_ps = '0;
    if (first_fall != 0 && first_fall <= longint'(s.at_ps)) begin s.reset_ps = 64'(first_fall); first_fall = 0; end
    slots[slot_count % DEPTH] = s;
    if (s.cs_n !== 1'b1) begin commands[command_count % DEPTH] = s; command_count++; end
    slot_count++;
  endfunction

  function automatic void pins_are(logic reset_n, logic cke, longint now);
    if (reset_n !== reset_now) begin
      if (reset_n === 1'b1) low_ps = reset_now === 1'b0 && cke_now === 1'b0 ? now - (reset_changed > cke_changed ? reset_changed : cke_changed) : 0;
      if (reset_n === 1'b0) begin reset_fell = now; if (first_fall == 0) first_fall = now; foreach (rows[b]) rows[b] = 'x; end
      reset_now = reset_n; reset_changed = now;
    end
    if (cke !== cke_now) begin
      if (cke === 1'b1) high_ps = reset_now === 1'b1 ? now - reset_changed : 0;
      cke_now = cke; cke_changed = now;
    end
  endfunction

  task automatic next_slot(ref int unsigned seen, output slot_t s);
    wait (slot_count != seen);
    if (slot_count - seen > DEPTH) begin $error("STREAM: a reader has lost %0d slots", slot_count - seen - DEPTH); seen = slot_count - DEPTH; end
    s = slots[seen % DEPTH];
    seen++;
  endtask

  // The slots with CS_n low (or unknown), also those with a code that is no command
  task automatic next_command(ref int unsigned seen, output slot_t s);
    wait (command_count != seen);
    if (command_count - seen > DEPTH) begin $error("STREAM: a reader has lost %0d commands", command_count - seen - DEPTH); seen = command_count - DEPTH; end
    s = commands[seen % DEPTH];
    seen++;
  endtask
endinterface
