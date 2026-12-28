// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The checkers of the DRAM commands in the bench of the block: one ddr_rules at the PHY interface with the limits of the
// registers, and one at the pins with those of the device (docs/notes/d4-rules.md). A test changes the variables of this
// module through the class ddr_mc_rules, before the DRAM is started.
module ddr_mc_checks
  import ddr_pkg::*, ddr_rules_pkg::*;
(
  apb_if  apb,
  axi4_if axi,
  dfi_if  dfi,
  ddr4_if pins,
  input int dram_cl, dram_cwl                          // the latencies that the DRAM has from its mode registers
);
  limits_t   device = device_limits(1600);             // of the pins, and the waits of the start for both places
  settings_t phy_cfg = phy_settings(1600), pin_cfg = pin_settings(1600);
  limits_t   registers;
  logic      enable, busy;
  logic [2:0] postpone;

  ddr_cmd_if phy_cmds (), pin_cmds ();
  dfi_mon    u_dfi_mon (.dfi, .out(phy_cmds));
  pin_mon    u_pin_mon (.pins, .out(pin_cmds));

  ddr_mc_register_view    u_view (.apb, .axi, .dfi, .start(device), .limits(registers), .enable, .busy, .postpone);
  ddr_rules               u_phy_rules (.in(phy_cmds), .lim(registers), .cfg(phy_cfg), .enable, .busy, .postpone);
  ddr_rules #(.AT_PINS(1'b1)) u_pin_rules (.in(pin_cmds), .lim(device), .cfg(pin_cfg));

  // Sections 5.3 and 9.2: when software enables the block, CL and CWL of LAT are those of the mode registers. Without this the
  // data comes wrong, and nothing says why. A test that keeps the DRAM in reset has no mode registers
  logic was_enabled = 1'b0;
  always @(posedge apb.clk) begin
    was_enabled <= enable === 1'b1;
    if (enable === 1'b1 && !was_enabled && dfi.phy_reset_n === 1'b1 && (registers.cl != dram_cl || registers.cwl != dram_cwl))
      $error("LATENCY: the block is enabled with CL %0d and CWL %0d in LAT, and the mode registers of the DRAM give %0d and %0d", registers.cl, registers.cwl, dram_cl, dram_cwl);
  end
endmodule

// STAT_CYCLES adds 1 in each cycle in which STATUS.BUSY is 1 (section 5.10). The ports leave open for up to 4 cycles when BUSY falls,
// and the scoreboard with them, so a cycle too many can hide there. This module looks inside the block instead: `busy` and `count` are what
// the registers STATUS and STAT_CYCLES show, and each edge is judged by itself. The clear and the reset come from the ports.
module ddr_mc_busy_count
  import ddr_mc_env_pkg::*;
(
  apb_if             apb,
  input logic        busy,
  input logic [31:0] count
);
  logic        started = 1'b0;                         // before the first reset nothing is specified
  logic [31:0] wanted;
  wire         taken = apb.psel === 1'b1 && apb.penable === 1'b1 && apb.pready === 1'b1 && apb.pslverr === 1'b0;
  wire [11:0]  offset = apb.paddr[11:0];
  wire         clear = taken && apb.pwrite && offset == R_STAT_CLEAR && apb.pwdata[0];

  always @(posedge apb.clk)
    if (apb.rst_n !== 1'b1) begin started <= 1'b1; wanted <= '0; end
    else if (started) begin
      if ($isunknown(busy) || count !== wanted) $error("BUSY_COUNT: STAT_CYCLES has %0d and not %0d, and STATUS.BUSY is %b", count, wanted, busy);
      if (taken && !apb.pwrite && offset == R_STATUS && apb.prdata[0] !== busy) $error("BUSY_READ: STATUS.BUSY reads as %b, and inside the block it is %b", apb.prdata[0], busy);
      if (taken && !apb.pwrite && offset == R_STAT_CYCLES && apb.prdata !== count) $error("BUSY_READ: STAT_CYCLES reads as %0d, and inside the block it is %0d", apb.prdata, count);
      // From the value that is there, so that each wrong edge gives one message
      wanted <= clear ? 32'd0 : count + 32'(busy);
    end
endmodule

// The registers that ddr_rules needs, as the accesses on APB have left them. No signal from inside the block is in use, so a
// block that keeps another value than the one it has accepted shows as a broken limit.
//
// STATUS.BUSY is not at the ports. `busy` is 1 while a burst is outstanding or a request waits, in the words of the sections 1.4
// and 2.3, and during a command of software, whose length section 5.2 gives. After a disable it is 1 until the bus shows that the
// work has ended: a read of STATUS, or a write that the block accepts only when it is idle. The block may keep STATUS.BUSY at 1
// for up to 4 cycles more (5.1#14), but the rules of the refresh count from the last request and not from STATUS.BUSY.
module ddr_mc_register_view
  import ddr_pkg::*, ddr_mc_env_pkg::*;
(
  apb_if         apb,
  axi4_if        axi,
  dfi_if         dfi,
  input limits_t start,                                // TXPR, TMRD, TMOD, TZQINIT and TDLLK have no register
  output limits_t limits,
  output logic   enable, busy,
  output logic [2:0] postpone
);
  logic [31:0] stored[12'h068];
  logic        draining, commanded;                    // after a disable; a command of software is under way
  int          rest;                                   // the cycles of its wait that are left, or -1 before the command
  wire         taken = apb.psel === 1'b1 && apb.penable === 1'b1 && apb.pready === 1'b1 && apb.pslverr === 1'b0;
  wire [11:0]  offset = apb.paddr[11:0];
  wire         written = taken && apb.pwrite === 1'b1;
  wire         enabling = written && offset == R_CTRL && apb.pwdata[0];
  wire         shows_idle = (written && needs_idle(offset)) || (enabling && !enable) ||
                            (taken && !apb.pwrite && offset == R_STATUS && apb.prdata[0] === 1'b0);

  always @(posedge apb.clk)
    if (!apb.rst_n) begin
      foreach (stored[n]) stored[n] <= reset_value(12'(n));
      draining <= 1'b0; commanded <= 1'b0; rest <= -1;
    end else begin
      if (written && stored_bits(offset) != 0) stored[offset] <= apb.pwdata & stored_bits(offset);
      if (shows_idle) draining <= 1'b0;
      if (written && offset == R_CTRL && !apb.pwdata[0] && enable) draining <= 1'b1;
      if (written && offset == R_SW_CMD) begin commanded <= 1'b1; rest <= -1; stored[R_SW_CMD] <= apb.pwdata; end
      else if (commanded) begin
        // The command stands in phase 0 (section 5.2). BUSY is 1 for WAIT more cycles
        if (rest < 0 && dfi.phy_cs_n[0] === 1'b0) begin
          rest <= int'(stored[R_SW_CMD][31:20]) - 1;
          if (stored[R_SW_CMD][31:20] == 0) commanded <= 1'b0;
        end else if (rest == 0) begin commanded <= 1'b0; rest <= -1; end
        else if (rest > 0) rest <= rest - 1;
      end
    end

  // The bursts that are outstanding, and the lines that have no READ or WRITE yet. Those of a write count from its address on
  int  bursts, lines;
  wire takes_read = axi.arvalid === 1'b1 && axi.arready === 1'b1, takes_write = axi.awvalid === 1'b1 && axi.awready === 1'b1;

  function automatic int lines_of(logic [31:0] addr, logic [7:0] len, logic [2:0] size, logic [1:0] burst);
    if (burst != 2'b01 || size != 3'd3 || !inside_memory(stored[R_MAP][5:4], addr)) return 0;   // refused (section 6.2)
    return (int'(addr[3]) + int'(len)) / 2 + 1;
  endfunction

  function automatic int columns();
    columns = 0;
    for (int p = 0; p < 4; p++)
      if (dfi.phy_cs_n[p] === 1'b0 && dfi.phy_act_n[p] === 1'b1 && dfi.phy_a[17*p+14 +: 3] inside {3'b101, 3'b100}) columns++;
  endfunction

  always @(posedge axi.clk)
    if (!axi.rst_n) begin bursts <= 0; lines <= 0; end
    else begin
      bursts <= bursts + int'(takes_read) + int'(takes_write) - int'(axi.rvalid === 1'b1 && axi.rready === 1'b1 && axi.rlast === 1'b1) - int'(axi.bvalid === 1'b1 && axi.bready === 1'b1);
      lines <= lines + (takes_read ? lines_of(axi.araddr, axi.arlen, axi.arsize, axi.arburst) : 0) + (takes_write ? lines_of(axi.awaddr, axi.awlen, axi.awsize, axi.awburst) : 0) - columns();
    end

  assign enable = stored[R_CTRL][0];
  assign postpone = stored[R_REFRESH][18:16];
  assign busy = commanded || (draining && !shows_idle) || bursts > 0 || lines > 0 || takes_read;

  always_comb begin
    limits = start;
    limits.trcd = int'(stored[R_TIM0][4:0]); limits.trp = int'(stored[R_TIM0][12:8]); limits.tras = int'(stored[R_TIM0][21:16]); limits.trtp = int'(stored[R_TIM0][27:24]);
    limits.trc = int'(stored[R_TIM1][6:0]); limits.twr = int'(stored[R_TIM1][12:8]); limits.trfc = int'(stored[R_TIM1][25:16]);
    limits.trrd_s = int'(stored[R_TIM2][3:0]); limits.trrd_l = int'(stored[R_TIM2][7:4]); limits.tfaw = int'(stored[R_TIM2][13:8]); limits.tccd_l = int'(stored[R_TIM2][19:16]);
    limits.twtr_s = int'(stored[R_TIM3][3:0]); limits.twtr_l = int'(stored[R_TIM3][7:4]); limits.trtw = int'(stored[R_TIM3][12:8]);
    limits.cl = int'(stored[R_LAT][4:0]); limits.cwl = int'(stored[R_LAT][12:8]);
    limits.trefi = int'(stored[R_REFRESH][12:0]); limits.row_bits = 14 + int'(stored[R_MAP][5:4]);
  end
endmodule
