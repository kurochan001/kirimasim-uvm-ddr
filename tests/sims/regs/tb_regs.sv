// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The generated register block of ddr_mc, without UVM and without the rest of the design. The function regs_limits of
// sims_ddr_mc.py writes the file VECTORS from the register description: for each field its first and last legal value and
// the values beside them. Here each of them is written while the block is idle, busy and enabled.
module tb;
  typedef struct packed {logic [11:0] address; logic [31:0] data; logic legal; logic always_writable; logic [31:0] reads;} vector_t;
  localparam vector_t VECTORS [] = '{
`include `VECTORS
  };

  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  logic [11:0] paddr = '0;
  logic        psel = 1'b0, penable = 1'b0, pwrite = 1'b0, pready, pslverr, busy = 1'b0, enable, rise, op_we, clear_we;
  logic [31:0] pwdata = '0, prdata;
  logic [3:0]  pstrb = '0;
  logic [2:0]  events = '0, status;
  logic [13:0] cmd_a;
  logic [1:0]  cmd_ba, cmd_op;
  logic        cmd_bg;
  logic [11:0] cmd_wait;

  // The ports that nobody looks at stay open
  ddr_mc_regs dut (
      .clk, .rst_n, .paddr, .psel, .penable, .pwrite, .pwdata, .pstrb, .pready, .prdata, .pslverr,
      .ctrl_enable_o(enable), .ctrl_enable_rise_o(rise), .status_busy_i(busy), .status_ref_debt_i(4'd9), .pins_reset_n_o(), .pins_cke_o(),
      .sw_cmd_a_o(cmd_a), .sw_cmd_a_we_o(), .sw_cmd_ba_o(cmd_ba), .sw_cmd_ba_we_o(), .sw_cmd_bg_o(cmd_bg), .sw_cmd_bg_we_o(),
      .sw_cmd_op_o(cmd_op), .sw_cmd_op_we_o(op_we), .sw_cmd_wait_o(cmd_wait), .sw_cmd_wait_we_o(),
      .sched_max_pass_o(), .map_mode_o(), .map_rows_o(), .refresh_trefi_o(), .refresh_postpone_o(),
      .tim0_trcd_o(), .tim0_trp_o(), .tim0_tras_o(), .tim0_trtp_o(), .tim1_trc_o(), .tim1_twr_o(), .tim1_trfc_o(),
      .tim2_trrd_s_o(), .tim2_trrd_l_o(), .tim2_tfaw_o(), .tim2_tccd_l_o(), .tim3_twtr_s_o(), .tim3_twtr_l_o(), .tim3_trtw_o(), .lat_cl_o(), .lat_cwl_o(),
      .int_status_axi_err_set_i(events[0]), .int_status_axi_err_o(status[0]), .int_status_axi_err_clear_o(),
      .int_status_ref_late_set_i(events[1]), .int_status_ref_late_o(status[1]), .int_status_ref_late_clear_o(),
      .int_status_idle_set_i(events[2]), .int_status_idle_o(status[2]), .int_status_idle_clear_o(),
      .int_enable_axi_err_o(), .int_enable_ref_late_o(), .int_enable_idle_o(),
      .err_info_valid_set_i(1'b0), .err_info_valid_o(), .err_info_valid_clear_o(), .err_info_overflow_set_i(1'b0), .err_info_overflow_o(), .err_info_overflow_clear_o(),
      .err_info_write_i(1'b1), .err_info_resp_i(2'd3), .err_info_id_i(4'hc), .err_addr_addr_i(32'h1234_5678),
      .stat_rd_count_i(32'd1), .stat_wr_count_i(32'd2), .stat_act_count_i(32'd3), .stat_ref_count_i(32'd4), .stat_cycles_count_i(32'd5),
      .stat_clear_clear_o(), .stat_clear_clear_we_o(clear_we));

  int checks = 0, commands = 0, clears = 0, rises = 0;
  always @(posedge clk) begin commands += op_we; clears += clear_we; rises += rise; end

  function automatic void check(string what, logic [31:0] got, logic [31:0] expected);
    checks++;
    if (got !== expected) $error("%s: got %h, expected %h", what, got, expected);
  endfunction

  task automatic access(logic write, logic [11:0] address, logic [31:0] data, logic refused, logic [31:0] expected = '0, logic [3:0] strobe = 4'hf);
    @(negedge clk);
    psel = 1'b1; penable = 1'b0; pwrite = write; paddr = address; pwdata = data; pstrb = write ? strobe : 4'h0;
    #1 check("PSLVERR in the setup phase", 32'(pslverr), 32'd0);
    @(negedge clk) penable = 1'b1;
    #1 check($sformatf("%s 0x%h with %h: PSLVERR", write ? "write" : "read", address, data), 32'(pslverr), 32'(refused));
    check("PREADY", 32'(pready), 32'd1);
    check($sformatf("PRDATA of 0x%h", address), prdata, write ? 32'd0 : expected);
    @(negedge clk) begin psel = 1'b0; penable = 1'b0; end
  endtask

  initial begin
    repeat (2) @(negedge clk);
    rst_n = 1'b1;
    // What stands in no register that software can write
    access(1'b0, 12'h000, 0, 1'b0, 32'hdd40_0100);
    access(1'b0, 12'h008, 0, 1'b0, 32'h0000_0090);
    access(1'b0, 12'h048, 0, 1'b0, 32'h0000_c310);
    access(1'b0, 12'h04c, 0, 1'b0, 32'h1234_5678);
    for (int n = 0; n < 5; n++) access(1'b0, 12'(12'h050 + 4*n), 0, 1'b0, 32'(n + 1));
    // The reset values. The first vector of a register has them
    foreach (VECTORS[i]) if (i == 0 || VECTORS[i].address != VECTORS[i-1].address) access(1'b0, VECTORS[i].address, 0, 1'b0, VECTORS[i].data);
    // Offsets without a register, and strobes other than 0xF
    foreach (VECTORS[i]) if (i == 0 || VECTORS[i].address != VECTORS[i-1].address) access(1'b1, VECTORS[i].address, VECTORS[i].reads, 1'b1, 0, 4'(i % 15));
    access(1'b0, 12'h034, 0, 1'b1); access(1'b1, 12'h03c, 0, 1'b1); access(1'b0, 12'h068, 0, 1'b1); access(1'b0, 12'h002, 0, 1'b1); access(1'b1, 12'hffc, 0, 1'b1);
    // Each limit from both sides: idle, busy, enabled
    for (int state = 0; state < 3; state++) begin
      logic [31:0] value [logic [11:0]];
      foreach (VECTORS[i]) if (!value.exists(VECTORS[i].address)) begin
        busy = 1'b0;
        access(1'b1, VECTORS[i].address, VECTORS[i].data, 1'b0);
        value[VECTORS[i].address] = VECTORS[i].reads;
      end
      busy = state == 1;
      if (state == 2) access(1'b1, 12'h004, 32'd1, 1'b0);
      foreach (VECTORS[i]) begin
        automatic logic refused = !VECTORS[i].legal || state != 0 && !VECTORS[i].always_writable;
        access(1'b1, VECTORS[i].address, VECTORS[i].data, refused);
        if (!refused) value[VECTORS[i].address] = VECTORS[i].reads;
        access(1'b0, VECTORS[i].address, 0, 1'b0, value[VECTORS[i].address]);
      end
      if (state == 1) begin access(1'b1, 12'h004, 32'd1, 1'b1); access(1'b1, 12'h010, 32'd0, 1'b1); end
    end
    check("one rise of the enable", 32'(rises), 32'd1);
    check("no command yet", 32'(commands), 32'd0);
    // A command of software, and the clear of the counters
    access(1'b1, 12'h004, 32'd0, 1'b0);
    fork
      access(1'b1, 12'h010, {12'habc, 1'b0, 2'd3, 1'b1, 2'd2, 14'h2a5a}, 1'b0);
      @(posedge clk iff op_we) check("the fields of the command", {1'b0, cmd_wait, cmd_op, cmd_bg, cmd_ba, cmd_a}, {1'b0, 12'habc, 2'd3, 1'b1, 2'd2, 14'h2a5a});
    join
    access(1'b0, 12'h010, 0, 1'b0, 32'd0);
    access(1'b1, 12'h064, 32'd1, 1'b0);
    check("one command and one clear", 32'(100 * commands + clears), 32'd101);
    // A bit that the hardware sets while software clears it
    @(negedge clk) events = 3'b111;
    @(negedge clk) events = '0;
    access(1'b0, 12'h040, 0, 1'b0, 32'd7);
    access(1'b1, 12'h040, 32'd2, 1'b0);
    access(1'b0, 12'h040, 0, 1'b0, 32'd5);
    fork
      access(1'b1, 12'h040, 32'd5, 1'b0);
      begin wait (penable); events = 3'b001; @(negedge clk) events = '0; end
    join
    access(1'b0, 12'h040, 0, 1'b0, 32'd1);
    check("the outputs", 32'(status), 32'd1);
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
