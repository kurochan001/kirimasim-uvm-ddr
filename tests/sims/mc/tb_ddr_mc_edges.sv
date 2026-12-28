// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The whole design ddr_mc without UVM, one case after the other: the values after a reset, the commands of software, the
// counters, the interrupts, the turn of the read bursts, and resets in the middle of the work. The random traffic, the
// limits between commands and the data are the subject of tb_ddr_mc.
//
// This bench belongs to the session that writes the RTL (step D2), as tb_ddr_mc does.
module automatic tb;
  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  int cycle = 0;   // the number of the cycle that ends at the next rising edge
  always @(posedge clk) cycle <= cycle + 1;
  int checks = 0;

  function automatic int between(int low, int high);
    return $urandom_range(high, low);
  endfunction

  logic [11:0]  paddr = '0;
  logic         psel = 1'b0, penable = 1'b0, pwrite = 1'b0, pready, pslverr, irq;
  logic [31:0]  pwdata = '0, prdata;
  logic [3:0]   pstrb = '0;
  logic [3:0]   arid = '0, awid = '0, rid, bid;
  logic [31:0]  araddr = '0, awaddr = '0;
  logic [7:0]   arlen = '0, awlen = '0, wstrb = 8'hff;
  logic [2:0]   arsize = 3'd3, awsize = 3'd3;
  logic [1:0]   arburst = 2'd1, awburst = 2'd1, rresp, bresp;
  logic         arvalid = 1'b0, arready, awvalid = 1'b0, awready, wvalid = 1'b0, wready, wlast = 1'b0, rvalid, rready = 1'b0, rlast, bvalid, bready = 1'b0;
  logic [63:0]  wdata = '0, rdata;
  logic         phy_reset_n, phy_cke, phy_rddata_valid = 1'b0;
  logic [3:0]   phy_cs_n, phy_act_n, phy_bg, phy_wrdata_en, phy_rddata_en;
  logic [7:0]   phy_ba;
  logic [67:0]  phy_a;
  logic [127:0] phy_wrdata, phy_rddata = '0;
  logic [15:0]  phy_wrdata_mask;

  ddr_mc dut (
    .clk, .rst_n, .paddr, .psel, .penable, .pwrite, .pwdata, .pstrb, .pready, .prdata, .pslverr,
    .s_axi_arid(arid), .s_axi_araddr(araddr), .s_axi_arlen(arlen), .s_axi_arsize(arsize), .s_axi_arburst(arburst), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
    .s_axi_rid(rid), .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rlast(rlast), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
    .s_axi_awid(awid), .s_axi_awaddr(awaddr), .s_axi_awlen(awlen), .s_axi_awsize(awsize), .s_axi_awburst(awburst), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
    .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wlast(wlast), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
    .s_axi_bid(bid), .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
    .phy_reset_n, .phy_cke, .phy_cs_n, .phy_act_n, .phy_bg, .phy_ba, .phy_a, .phy_wrdata_en, .phy_wrdata, .phy_wrdata_mask, .phy_rddata_en,
    .phy_rddata, .phy_rddata_valid, .irq
  );

  // What the pins show ----------------------------------------------------------------------------

  // Totals of READ, WRITE, ACTIVATE, REFRESH and cycles with BUSY since the last clear of the counters, by cycle
  int   totals [5] = '{default: 0}, totals_at [5][int];
  int   commands = 0, command_at = 0, command_phase = 0, lines = 0, slots = 0;
  logic [19:0] command_bits;
  bit   line_due [2] = '{default: 1'b0};
  int   aw_open = 0;                   // write bursts whose data is not complete
  int   beats [16] = '{default: 0};    // of the read data, by ID

  always @(posedge clk) begin
    if (!rst_n) begin
      slots = 0;
      line_due = '{default: 1'b0};
      aw_open = 0;
      phy_rddata_valid <= #1 1'b0;
    end else begin
      for (int p = 0; p < 4; p++) begin
        if (!phy_cs_n[p]) begin
          logic [2:0] code = phy_a[17*p + 14 +: 3];
          commands++;
          command_at    = cycle;
          command_phase = p;
          command_bits  = {phy_bg[p], phy_ba[2*p +: 2], phy_a[17*p +: 17]};
          if (!phy_act_n[p]) totals[2]++;
          else if (code == 3'd5) totals[0]++;
          else if (code == 3'd4) totals[1]++;
          else if (code == 3'd1) totals[3]++;
        end
        if (phy_rddata_en[p]) slots++;
      end
      totals[4] += 32'(dut.busy);
      // The PHY returns a line 2 cycles after its last slot
      phy_rddata_valid <= #1 line_due[1];
      phy_rddata       <= #1 {4{$urandom}};
      line_due[1] = line_due[0];
      line_due[0] = slots >= 4;
      if (slots >= 4) slots -= 4;
      checks++;
      if (wready && aw_open == 0 && !(awvalid && awready)) $error("WREADY: 1 without an address for the next beat");
      if (awvalid && awready) aw_open++;
      if (wvalid && wready && wlast) aw_open--;
      if (rvalid && rready) beats[rid]++;
      // irq is the AND of the two registers in every cycle (section 5.9)
      if (irq !== |(dut.u_regs.int_status_axi_err_o & dut.u_regs.int_enable_axi_err_o | dut.u_regs.int_status_ref_late_o & dut.u_regs.int_enable_ref_late_o
                    | dut.u_regs.int_status_idle_o & dut.u_regs.int_enable_idle_o)) $error("IRQ: irq is %b", irq);
    end
    foreach (totals[n]) totals_at[n][cycle] = totals[n];
  end

  // The registers ---------------------------------------------------------------------------------

  int access_at;   // the cycle that ends with the access
  task apb(input logic write, input logic [11:0] address, input logic [31:0] data, output logic [31:0] value, input logic refused = 1'b0);
    @(posedge clk) #1;
    psel = 1'b1; penable = 1'b0; pwrite = write; paddr = address; pwdata = data; pstrb = write ? 4'hf : 4'h0;
    @(posedge clk) #1 penable = 1'b1;
    @(posedge clk);
    value = prdata;
    access_at = cycle;
    checks++;
    if (pslverr !== refused || pready !== 1'b1) $error("APB: PSLVERR is %b for the access to %h with %h", pslverr, address, data);
    #1 psel = 1'b0; penable = 1'b0;
  endtask
  task put(logic [11:0] address, logic [31:0] data);
    logic [31:0] none;
    apb(1'b1, address, data, none);
  endtask
  task expect_value(string what, logic [11:0] address, logic [31:0] expected, logic [31:0] care = '1);
    logic [31:0] value;
    apb(1'b0, address, 32'd0, value);
    checks++;
    if ((value & care) !== (expected & care)) $error("REGISTER %s: %h, expected %h", what, value, expected);
  endtask
  task until_idle();
    logic [31:0] status = 32'd1;
    for (int tries = 0; tries < 10000 && status[0]; tries++) apb(1'b0, 12'h008, 32'd0, status);
    checks++;
    if (status[0] !== 1'b0) $error("BUSY: STATUS.BUSY stays 1");
  endtask

  // Commands of software (section 5.2) -------------------------------------------------------------

  task software(logic [1:0] op, int wait_cycles);
    logic [2:0]  bank = 3'($urandom);
    logic [13:0] a = 14'($urandom);
    logic [31:0] none;
    int from, before_it = commands, last;
    put(12'h010, {12'(wait_cycles), 1'b0, op, bank[2], bank[1:0], a});
    from = access_at;
    // A second write while the command is under way is refused, and it sends nothing
    if (wait_cycles > 9) apb(1'b1, 12'h010, 32'h0000_0400, none, 1'b1);
    while (commands == before_it && cycle < from + 9) @(posedge clk);
    #1 checks++;
    if (commands != before_it + 1 || command_at - from > 4) begin
      $error("SW_CMD: %0d commands, the last one %0d cycles after the write", commands - before_it, command_at - from);
      return;
    end
    if (command_phase != 0) $error("SW_CMD: the command stands in the phase %0d", command_phase);
    if (command_bits !== {bank, op == 2'd0 ? 3'd0 : op == 2'd1 ? 3'd1 : op == 2'd2 ? 3'd2 : 3'd6, a}) $error("SW_CMD: %h for the operation %0d", command_bits, op);
    // BUSY is 1 from the first cycle after the write to WAIT cycles after the command, and 0 at most 4 cycles later
    last = command_at + wait_cycles;
    while (cycle < last + 6) @(posedge clk);
    checks++;
    for (int n = from + 1; n <= last; n++) if (totals_at[4][n] != totals_at[4][n-1] + 1) begin
      $error("SW_CMD: BUSY is 0 in the cycle %0d of %0d", n - from, last - from);
      break;
    end
    if (totals_at[4][last + 5] != totals_at[4][last + 4]) $error("SW_CMD: BUSY is still 1 in the cycle 5 after a wait of %0d", wait_cycles);
    if (commands != before_it + 1) $error("SW_CMD: %0d commands for one write", commands - before_it);
    expect_value("STATUS", 12'h008, 32'd0);
  endtask

  // The start without the waits of a real DRAM
  task start();
    put(12'h00C, 32'h1);
    put(12'h00C, 32'h3);
    checks++;
    repeat (2) @(posedge clk);
    #1 if ({phy_reset_n, phy_cke} !== 2'b11) $error("PINS: %b", {phy_reset_n, phy_cke});
  endtask

  // Bursts ----------------------------------------------------------------------------------------

  task read(logic [3:0] id, logic [31:0] address, int length);
    arvalid = 1'b1; arid = id; araddr = address; arlen = 8'(length - 1);
    do @(posedge clk); while (!arready);
    #1 arvalid = 1'b0;
  endtask
  task write(logic [3:0] id, logic [31:0] address, int length);
    awvalid = 1'b1; awid = id; awaddr = address; awlen = 8'(length - 1);
    do @(posedge clk); while (!awready);
    #1 awvalid = 1'b0;
    for (int n = 0; n < length; n++) begin
      wvalid = 1'b1; wdata = {$urandom, $urandom}; wlast = n == length - 1;
      do @(posedge clk); while (!wready);
      #1;
    end
    wvalid = 1'b0;
  endtask

  // Served, outside the memory, a FIXED burst, and a size of 4 bytes
  logic [36:0] kinds [4] = '{{32'h0000_0100, 3'd3, 2'd1}, {32'h4000_0100, 3'd3, 2'd1}, {32'h0000_0100, 3'd3, 2'd0}, {32'h0000_0100, 3'd2, 2'd1}};

  // The response of a write comes after its last beat (sections 2.3 and 6.2), however late that one is. Nothing else is
  // under way, so nothing else can hold the response back.
  task late_data();
    put(12'h004, 32'h1);
    bready = 1'b0;
    foreach (kinds[n]) for (int length = 1; length <= 5; length += 2) begin
      int early_at = 0;
      awvalid = 1'b1; awid = 4'(n); awlen = 8'(length - 1);
      {awaddr, awsize, awburst} = kinds[n];
      do @(posedge clk); while (!awready);
      #1 awvalid = 1'b0;
      for (int beat = 0; beat < length; beat++) begin
        repeat (12) begin @(posedge clk) #1; if (bvalid) early_at = cycle; end
        wvalid = 1'b1; wlast = beat == length - 1; wstrb = 8'h00;
        do @(posedge clk); while (!wready);
        #1 wvalid = 1'b0;
      end
      checks++;
      if (early_at != 0) $error("B: a response before the last beat, kind %0d with %0d beats", n, length);
      for (int k = 0; k < 40 && !bvalid; k++) @(posedge clk) #1;
      if (bvalid !== 1'b1 || bid !== 4'(n) || bresp !== (n == 0 ? 2'd0 : n == 1 ? 2'd3 : 2'd2)) $error("B: bvalid %b, bid %0d, bresp %0d after the kind %0d", bvalid, bid, bresp, n);
      bready = 1'b1;
      @(posedge clk) #1 bready = 1'b0;
    end
    awsize = 3'd3; awburst = 2'd1; wstrb = 8'hff; bready = 1'b1;
    put(12'h004, 32'h0);
    until_idle();
  endtask
  // Counters (section 5.10) ------------------------------------------------------------------------

  // A counter of commands is at most 3 cycles before or after the pins
  task counter(string what, int which);
    logic [31:0] value;
    int at;
    apb(1'b0, 12'h050 + 12'(4 * which), 32'd0, value);
    at = access_at;
    while (cycle < at + 5) @(posedge clk);
    checks++;
    if (32'(value) < totals_at[which][at - 4] || 32'(value) > totals_at[which][at + 3]) $error("STAT %s: %0d in the cycle %0d, the pins say %0d to %0d", what, value, at, totals_at[which][at - 4], totals_at[which][at + 3]);
  endtask
  // BUSY in the cycle of the read itself is not counted yet
  task busy_cycles(int from);
    logic [31:0] value;
    apb(1'b0, 12'h060, 32'd0, value);
    #1 checks++;
    if (32'(value) != totals_at[4][access_at - 1] - from) $error("STAT_CYCLES: %0d, expected %0d", value, totals_at[4][access_at - 1] - from);
  endtask

  task counters();
    int from;
    logic [31:0] refreshes;
    string names [4] = '{"RD", "WR", "ACT", "REF"};
    fork
      begin
        for (int n = 0; n < 30; n++) begin
          read(4'(n), 32'($urandom_range(32'hffff)) << 12, between(1, 16));
          write(4'(n), 32'($urandom_range(32'hffff)) << 12, between(1, 16));
        end
      end
      for (int n = 0; n < 60; n++) counter(names[n % 4], n % 4);
      for (int n = 0; n < 1500; n++) begin @(posedge clk); #1 rready = 1'($urandom); bready = 1'($urandom); end
    join
    rready = 1'b1; bready = 1'b1;
    put(12'h004, 32'h0);
    until_idle();
    repeat (8) @(posedge clk);
    foreach (names[n]) expect_value({"STAT_", names[n]}, 12'h050 + 12'(4 * n), 32'(totals[n]));
    busy_cycles(0);
    // A clear with 0 changes nothing
    put(12'h064, 32'h0);
    foreach (names[n]) expect_value({"STAT_", names[n]}, 12'h050 + 12'(4 * n), 32'(totals[n]));
    // A clear while BUSY is 1: the cycle of the clear is lost, and every later one counts
    put(12'h010, {12'd60, 1'b0, 2'd1, 17'd0});
    put(12'h064, 32'h1);
    from = totals_at[4][access_at];
    busy_cycles(from);
    until_idle();
    busy_cycles(from);
    expect_value("STAT_RD after a clear", 12'h050, 32'd0);
    expect_value("STAT_WR after a clear", 12'h054, 32'd0);
    expect_value("STAT_ACT after a clear", 12'h058, 32'd0);
    // A REFRESH of software counts as one of the block does, and adds to no other counter
    apb(1'b0, 12'h05c, 32'd0, refreshes);
    for (int n = 1; n <= 3; n++) begin
      put(12'h010, {12'd60, 1'b0, 2'd1, 17'd0});
      until_idle();
      expect_value("STAT_REF after a REFRESH of software", 12'h05c, refreshes + 32'(n));
    end
    expect_value("STAT_ACT after a REFRESH of software", 12'h058, 32'd0);
  endtask

  // Interrupts (section 5.9) -----------------------------------------------------------------------

  // The bit is 1 at most 2 cycles after the edge of its event, with the interrupt enabled. Without it only the bit is set.
  task happened(string what, int which, int event_at, logic enabled);
    checks++;
    while (cycle < event_at + 3) @(posedge clk);   // the second cycle after the edge ends now
    if (irq !== enabled) $error("IRQ: irq is %b 2 cycles after %s, enabled %b", irq, what, enabled);
    expect_value("INT_STATUS", 12'h040, 32'd1 << which, 32'd1 << which);
    put(12'h044, 32'd1 << which);
    @(posedge clk) checks++;
    if (irq !== 1'b1) $error("IRQ: irq is %b with the bit and its enable at 1 (%s)", irq, what);
    put(12'h040, 32'd1 << which);
    @(posedge clk) checks++;
    if (irq !== 1'b0) $error("IRQ: irq stays 1 after the clear of %s", what);
    expect_value("INT_STATUS after the clear", 12'h040, 32'd0, 32'd1 << which);
  endtask

  task interrupts();
    int event_at;
    put(12'h040, 32'h7);
    for (int enabled = 0; enabled < 2; enabled++) begin
      // A command of software ends: BUSY goes from 1 to 0
      put(12'h044, enabled != 0 ? 32'h4 : 32'h3);
      put(12'h010, {12'd3, 1'b0, 2'd1, 17'd0});
      @(posedge clk iff dut.busy);
      @(posedge clk iff !dut.busy);
      happened("IDLE", 2, cycle, 1'(enabled));
      // A refused burst of each direction. The event is its address handshake.
      put(12'h004, 32'h1);
      for (int direction = 0; direction < 2; direction++) begin
        put(12'h044, enabled != 0 ? 32'h1 : 32'h6);
        put(12'h048, 32'h3);
        if (direction == 0) begin read(4'd5, 32'h4000_0000, 1); event_at = cycle - 1; end
        else begin
          awvalid = 1'b1; awid = 4'd9; awaddr = 32'h4000_0010; awlen = 8'd0;
          do @(posedge clk); while (!awready);
          event_at = cycle;
          #1 awvalid = 1'b0; wvalid = 1'b1; wlast = 1'b1;
          do @(posedge clk); while (!wready);
          #1 wvalid = 1'b0;
        end
        happened(direction == 0 ? "AXI_ERR of a read" : "AXI_ERR of a write", 0, event_at, 1'(enabled));
        expect_value("ERR_INFO", 12'h048, direction == 0 ? 32'h0000_5301 : 32'h0000_9311);
      end
      repeat (20) @(posedge clk);
      put(12'h004, 32'h0);
      until_idle();
      put(12'h040, 32'h7);
      // The ninth refresh that is due
      put(12'h01C, 32'd64);
      put(12'h024, {6'd0, 10'd1023, 3'd0, 5'd12, 1'd0, 7'd39});
      put(12'h044, enabled != 0 ? 32'h2 : 32'h5);
      put(12'h004, 32'h1);
      while (dut.debt != 4'd9) @(posedge clk);
      happened("REF_LATE", 1, cycle - 1, 1'(enabled));
      put(12'h004, 32'h0);
      until_idle();
      put(12'h040, 32'h7);
      put(12'h01C, 32'h0007_0618);
      put(12'h024, 32'h0118_0c27);
    end
    around(0, "AXI_ERR");
    around(1, "REF_LATE");
    around(2, "IDLE");
  endtask

  // A clear around the event: one that takes effect no later than the event leaves the bit at 1, and one from 3 cycles
  // after it on leaves 0. In between nothing is specified. The first round finds out when the event comes.
  task around(int which, string what);
    int event_at, cleared_at, begun, lead = 0;
    bit [9:0] seen = '0;   // the clears from 4 cycles before the event to 5 after it
    logic [31:0] value;
    if (which == 0) put(12'h004, 32'h1);
    if (which == 1) begin
      put(12'h01C, 32'd64);
      put(12'h024, {6'd0, 10'd1023, 3'd0, 5'd12, 1'd0, 7'd39});
    end
    for (int offset = -5; offset <= 5; offset++) begin
      put(12'h040, 32'h7);
      if (which == 0) repeat (12) @(posedge clk);
      if (which == 1) put(12'h004, 32'h1);
      if (which == 2) put(12'h010, {12'd30, 1'b0, 2'd1, 17'd0});
      begun = cycle;
      fork
        case (which)
          0: begin
            repeat (12) @(posedge clk);
            #1 read(4'd1, 32'h4000_0000, 1);
            event_at = cycle - 1;
          end
          1: begin
            while (dut.debt != 4'd9) @(posedge clk);
            event_at = cycle - 1;
          end
          default: begin
            @(posedge clk iff dut.busy);
            @(posedge clk iff !dut.busy);
            event_at = cycle - 1;
          end
        endcase
        if (lead != 0) begin
          repeat (lead + offset) @(posedge clk);
          put(12'h040, 32'd1 << which);
          cleared_at = access_at;
        end
      join
      if (lead == 0) lead = event_at - begun - 2;
      else begin
        repeat (6) @(posedge clk);
        apb(1'b0, 12'h040, 32'd0, value);
        checks++;
        if (cleared_at <= event_at && value[which] !== 1'b1) $error("W1C: a clear %0d cycles before the event of %s has taken it", event_at - cleared_at, what);
        if (cleared_at > event_at + 2 && value[which] !== 1'b0) $error("W1C: a clear %0d cycles after the event of %s does nothing", cleared_at - event_at, what);
        if (cleared_at >= event_at - 4 && cleared_at <= event_at + 5) seen[cleared_at - event_at + 4] = 1'b1;
      end
      if (which == 1) put(12'h004, 32'h0);
      if (which != 0) until_idle();
    end
    checks++;
    if (!seen[3] || !seen[4] || !seen[7]) $error("COVER: the clears around the event of %s stand at %b", what, seen);
    $display("AROUND %s %b", what, seen);
    if (which == 0) begin put(12'h004, 32'h0); until_idle(); end
    if (which == 1) begin
      put(12'h01C, 32'h0007_0618);
      put(12'h024, 32'h0118_0c27);
    end
    put(12'h040, 32'h7);
  endtask

  // The turn of the read bursts --------------------------------------------------------------------

  // One ID asks for short bursts without an end, most of them refused, so that their data is always there. Two bursts of
  // other IDs have to end all the same, while these requests go on. The manager takes a beat in one cycle of `every`.
  task turns(int every, bit served);
    int from [3], taken = 0;
    bit stop = 1'b0;
    put(12'h004, 32'h1);
    from = '{beats[0], beats[1], beats[2]};
    fork
      begin
        read(4'd0, 32'h4000_0000, 1);
        read(4'd1, 32'h0000_0000, 256);
        read(4'd2, 32'h0000_1000, 1);
        while (!stop) begin
          read(4'd0, served && taken % 4 == 0 ? 32'h0000_2000 : 32'h4000_0000, 1);
          taken++;
          if (every > 1) @(posedge clk iff cycle % every == 0) #1;
        end
      end
      while (!stop) begin @(posedge clk) #1 rready = cycle % every == every - 1; end
      begin
        for (int n = 0; n < 3000 * every && (beats[1] - from[1] < 256 || beats[2] - from[2] < 1); n++) @(posedge clk);
        checks++;
        if (beats[1] - from[1] != 256 || beats[2] - from[2] != 1)
          $error("TURN: %0d of 256 beats and %0d of 1, while %0d other bursts were served (a beat every %0d cycles)", beats[1] - from[1], beats[2] - from[2], beats[0] - from[0], every);
        stop = 1'b1;
      end
    join
    #1 rready = 1'b1;
    put(12'h004, 32'h0);
    until_idle();
  endtask

  // Resets (chapter 3) -----------------------------------------------------------------------------

  // Called just after the edge of a reset
  function void reset_values();
    checks++;
    if ({arready, awready, wready, rvalid, bvalid, irq, pslverr, prdata, pready} !== {39'd0, 1'b1}) $error("RESET: arready %b, awready %b, wready %b, rvalid %b, bvalid %b, irq %b, pslverr %b, prdata %h, pready %b", arready, awready, wready, rvalid, bvalid, irq, pslverr, prdata, pready);
    if ({phy_reset_n, phy_cke, phy_cs_n, phy_wrdata_en, phy_rddata_en} !== {2'b00, 4'hf, 8'd0}) $error("RESET: phy_reset_n %b, phy_cke %b, phy_cs_n %b, phy_wrdata_en %b, phy_rddata_en %b", phy_reset_n, phy_cke, phy_cs_n, phy_wrdata_en, phy_rddata_en);
    if (dut.debt !== 4'd0 || dut.busy !== 1'b0) $error("RESET: debt %0d, busy %b", dut.debt, dut.busy);
  endfunction

  // One edge with rst_n at 0, and nothing of the work before comes after it
  task reset();
    #1 rst_n = 1'b0;
    psel = 1'b0; penable = 1'b0; arvalid = 1'b0; awvalid = 1'b0; wvalid = 1'b0;
    @(posedge clk) #1 rst_n = 1'b1;
    reset_values();
    totals = '{default: 0};
    commands = 0;
    for (int n = 0; n < 60; n++) begin
      @(posedge clk) #1;
      checks++;
      if (arready || awready || wready || rvalid || bvalid || irq || phy_cs_n != 4'hf || phy_wrdata_en != 4'd0 || phy_rddata_en != 4'd0 || dut.busy) begin
        $error("RESET: something of the work before comes %0d cycles after the reset", n + 1);
        break;
      end
    end
    expect_value("CTRL", 12'h004, 32'd0);
    expect_value("STATUS", 12'h008, 32'd0);
    expect_value("PINS", 12'h00C, 32'd0);
    expect_value("REFRESH", 12'h01C, 32'h0007_0618);
    expect_value("STAT_RD", 12'h050, 32'd0);
    expect_value("STAT_WR", 12'h054, 32'd0);
    expect_value("STAT_ACT", 12'h058, 32'd0);
    expect_value("STAT_REF", 12'h05C, 32'd0);
    expect_value("STAT_CYCLES", 12'h060, 32'd0);
  endtask

  int in_data = 0, in_response = 0, in_wait = 0, in_refresh = 0;
  task resets();
    for (int n = 0; n < 40; n++) begin
      start();
      put(12'h01C, 32'd200);     // more refreshes than with the reset value
      if (n % 5 == 4) begin      // while a command of software waits
        put(12'h010, {12'd100, 1'b0, 2'(n), 17'h00400});
        repeat (between(0, 50)) @(posedge clk);
      end else begin
        put(12'h004, 32'h1);
        rready = n % 2 == 0; bready = n % 2 == 0;
        fork : work
          for (int k = 0; k < 200; k++) read(4'(k), 32'($urandom_range(32'hffff)) << 8, between(1, 16));
          for (int k = 0; k < 200; k++) write(4'(k), 32'($urandom_range(32'hffff)) << 8, between(1, 16));
        join_none
        repeat (between(20, 400)) @(posedge clk);
        // In every fifth round, the reset comes while a refresh is due
        for (int k = 0; k < 400 && n % 5 == 3 && dut.debt == 4'd0; k++) @(posedge clk) #1;
        disable work;
      end
      #1;
      in_data     += 32'(phy_wrdata_en != 4'd0 && phy_rddata_en == 4'd0 || phy_rddata_en != 4'd0);
      in_response += 32'(rvalid && !rready && bvalid && !bready);
      in_wait     += 32'(n % 5 == 4 && dut.busy);
      in_refresh  += 32'(dut.debt != 4'd0);
      reset();
      rready = 1'b1; bready = 1'b1;
      // The block works again: one write and one read
      start();
      put(12'h004, 32'h1);
      begin
        int was = beats[7];
        write(4'd7, 32'h0000_0300, 4);
        read(4'd7, 32'h0000_0300, 4);
        repeat (150) @(posedge clk);
        checks++;
        if (beats[7] != was + 4 || totals[0] != 2 || totals[1] != 2) $error("RESTART: %0d beats, %0d READ, %0d WRITE", beats[7] - was, totals[0], totals[1]);
      end
      put(12'h004, 32'h0);
      until_idle();
    end
    checks++;
    if (in_data == 0 || in_response == 0 || in_wait == 0 || in_refresh == 0)
      $error("COVER: resets in data %0d, with both responses held %0d, in a wait %0d, with a refresh due %0d", in_data, in_response, in_wait, in_refresh);
  endtask

  // The run, in parts that do not need each other: +PART=0 is the commands of software, 1 the counters and late data, 2 the
  // interrupts, 3 the turns and 4 the resets ------------------------------------------------------

  int part;
  int waits [6] = '{0, 1, 7, 255, 256, 4095};
  initial begin
    @(posedge clk) #1 reset_values();
    @(posedge clk) #1 rst_n = 1'b1;
    start();
    if ($value$plusargs("PART=%d", part) != 1 || !(part inside {[0:4]})) $fatal(1, "PART: a number from 0 to 4 is needed");
    if (part == 0) foreach (waits[n]) for (int op = 0; op < 4; op++) software(2'(op), waits[n]);
    rready = 1'b1; bready = 1'b1;
    put(12'h064, 32'h1);
    totals = '{default: 0};
    case (part)
      0: ;
      1: begin put(12'h004, 32'h1); counters(); late_data(); end
      2: interrupts();
      3: for (int every = 1; every <= 4; every++) begin turns(every, 1'b0); turns(every, 1'b1); end
      default: resets();
    endcase
    $display("DONE %0d cycles, resets in data %0d, in responses %0d, in waits %0d, with a refresh due %0d", cycle, in_data, in_response, in_wait, in_refresh);
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
