// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The memory controller ddr_mc: an AXI4 port, an APB port for the registers, and a PHY interface to one DDR4 SDRAM.
// docs/dut/ddr_mc_spec.docx is its specification.
//
//   AXI4 --> mc_axi --> mc_map --> mc_sched (mc_queue) --> mc_dfi --> PHY
//                                  |  mc_bank, mc_limits, mc_refresh
//   APB  --> ddr_mc_regs, mc_init (commands of software), mc_errlog, mc_stats

module ddr_mc #(
  parameter int unsigned QDEPTH = 8   // requests among which the block chooses, 4 to 16
) (
  input  logic         clk,
  input  logic         rst_n,
  input  logic [11:0]  paddr,
  input  logic         psel,
  input  logic         penable,
  input  logic         pwrite,
  input  logic [31:0]  pwdata,
  input  logic [3:0]   pstrb,
  output logic         pready,
  output logic [31:0]  prdata,
  output logic         pslverr,
  input  logic [3:0]   s_axi_arid,
  input  logic [31:0]  s_axi_araddr,
  input  logic [7:0]   s_axi_arlen,
  input  logic [2:0]   s_axi_arsize,
  input  logic [1:0]   s_axi_arburst,
  input  logic         s_axi_arvalid,
  output logic         s_axi_arready,
  output logic [3:0]   s_axi_rid,
  output logic [63:0]  s_axi_rdata,
  output logic [1:0]   s_axi_rresp,
  output logic         s_axi_rlast,
  output logic         s_axi_rvalid,
  input  logic         s_axi_rready,
  input  logic [3:0]   s_axi_awid,
  input  logic [31:0]  s_axi_awaddr,
  input  logic [7:0]   s_axi_awlen,
  input  logic [2:0]   s_axi_awsize,
  input  logic [1:0]   s_axi_awburst,
  input  logic         s_axi_awvalid,
  output logic         s_axi_awready,
  input  logic [63:0]  s_axi_wdata,
  input  logic [7:0]   s_axi_wstrb,
  input  logic         s_axi_wlast,
  input  logic         s_axi_wvalid,
  output logic         s_axi_wready,
  output logic [3:0]   s_axi_bid,
  output logic [1:0]   s_axi_bresp,
  output logic         s_axi_bvalid,
  input  logic         s_axi_bready,
  output logic         phy_reset_n,
  output logic         phy_cke,
  output logic [3:0]   phy_cs_n,
  output logic [3:0]   phy_act_n,
  output logic [3:0]   phy_bg,
  output logic [7:0]   phy_ba,
  output logic [67:0]  phy_a,
  output logic [3:0]   phy_wrdata_en,
  output logic [127:0] phy_wrdata,
  output logic [15:0]  phy_wrdata_mask,
  output logic [3:0]   phy_rddata_en,
  input  logic [127:0] phy_rddata,
  input  logic         phy_rddata_valid,
  output logic         irq
);

  // The blocks below get a legal depth in any case, so that the message about a wrong one stands alone
  localparam int unsigned DEPTH = QDEPTH < 4 || QDEPTH > 16 ? 4 : QDEPTH;
  if (QDEPTH != DEPTH) $error("ddr_mc: QDEPTH is not from 4 to 16");

  localparam int unsigned SLOT_W = 4;

  // Registers -------------------------------------------------------------------------------------

  logic        enable, busy, sw_start, sw_busy, stat_clear, stat_clear_we;
  logic [3:0]  debt;
  logic [13:0] sw_a;
  logic [1:0]  sw_ba, sw_op;
  logic        sw_bg;
  logic [11:0] sw_wait;
  logic [7:0]  max_pass;
  logic [1:0]  map_mode, map_rows;
  logic [12:0] trefi;
  logic [2:0]  postpone;
  logic [4:0]  trcd, trp, twr, trtw, cl, cwl;
  logic [5:0]  tras, tfaw;
  logic [3:0]  trtp, trrd_s, trrd_l, tccd_l, twtr_s, twtr_l;
  logic [6:0]  trc;
  logic [9:0]  trfc;
  logic        axi_error, late, idle_event, int_axi, int_late, int_idle, en_axi, en_late, en_idle;
  logic        log_valid, log_valid_clear, log_valid_set, log_overflow, log_overflow_clear, log_overflow_set, log_write;
  logic [1:0]  log_resp;
  logic [3:0]  log_id;
  logic [31:0] log_addr, count_rd, count_wr, count_act, count_refresh, count_busy;

  ddr_mc_regs u_regs (
    .clk, .rst_n, .paddr, .psel, .penable, .pwrite, .pwdata, .pstrb, .pready, .prdata, .pslverr,
    .ctrl_enable_o(enable), .ctrl_enable_rise_o(), .status_busy_i(busy), .status_ref_debt_i(debt),
    .pins_reset_n_o(phy_reset_n), .pins_cke_o(phy_cke),
    .sw_cmd_a_o(sw_a), .sw_cmd_a_we_o(), .sw_cmd_ba_o(sw_ba), .sw_cmd_ba_we_o(), .sw_cmd_bg_o(sw_bg), .sw_cmd_bg_we_o(),
    .sw_cmd_op_o(sw_op), .sw_cmd_op_we_o(sw_start), .sw_cmd_wait_o(sw_wait), .sw_cmd_wait_we_o(),
    .sched_max_pass_o(max_pass), .map_mode_o(map_mode), .map_rows_o(map_rows), .refresh_trefi_o(trefi), .refresh_postpone_o(postpone),
    .tim0_trcd_o(trcd), .tim0_trp_o(trp), .tim0_tras_o(tras), .tim0_trtp_o(trtp), .tim1_trc_o(trc), .tim1_twr_o(twr), .tim1_trfc_o(trfc),
    .tim2_trrd_s_o(trrd_s), .tim2_trrd_l_o(trrd_l), .tim2_tfaw_o(tfaw), .tim2_tccd_l_o(tccd_l),
    .tim3_twtr_s_o(twtr_s), .tim3_twtr_l_o(twtr_l), .tim3_trtw_o(trtw), .lat_cl_o(cl), .lat_cwl_o(cwl),
    .int_status_axi_err_set_i(axi_error), .int_status_axi_err_o(int_axi), .int_status_axi_err_clear_o(),
    .int_status_ref_late_set_i(late), .int_status_ref_late_o(int_late), .int_status_ref_late_clear_o(),
    .int_status_idle_set_i(idle_event), .int_status_idle_o(int_idle), .int_status_idle_clear_o(),
    .int_enable_axi_err_o(en_axi), .int_enable_ref_late_o(en_late), .int_enable_idle_o(en_idle),
    .err_info_valid_set_i(log_valid_set), .err_info_valid_o(log_valid), .err_info_valid_clear_o(log_valid_clear),
    .err_info_overflow_set_i(log_overflow_set), .err_info_overflow_o(log_overflow), .err_info_overflow_clear_o(log_overflow_clear),
    .err_info_write_i(log_write), .err_info_resp_i(log_resp), .err_info_id_i(log_id), .err_addr_addr_i(log_addr),
    .stat_rd_count_i(count_rd), .stat_wr_count_i(count_wr), .stat_act_count_i(count_act), .stat_ref_count_i(count_refresh), .stat_cycles_count_i(count_busy),
    .stat_clear_clear_o(stat_clear), .stat_clear_clear_we_o(stat_clear_we)
  );

  assign irq = int_axi && en_axi || int_late && en_late || int_idle && en_idle;

  // Bursts and requests ----------------------------------------------------------------------------

  logic              req, req_write, req_ready, read_sent, fetch, rd_error, wr_error, outstanding;
  logic [29:4]       req_line;
  logic [SLOT_W-1:0] req_slot, fetch_slot, col_slot;
  logic [127:0]      fetch_data;
  logic [15:0]       fetch_strb;
  logic [1:0]        rd_error_resp, wr_error_resp;

  mc_axi #(.SLOT_W(SLOT_W)) u_axi (
    .clk, .rst_n, .enable, .rows(map_rows),
    .arid(s_axi_arid), .araddr(s_axi_araddr), .arlen(s_axi_arlen), .arsize(s_axi_arsize), .arburst(s_axi_arburst), .arvalid(s_axi_arvalid), .arready(s_axi_arready),
    .rid(s_axi_rid), .rdata(s_axi_rdata), .rresp(s_axi_rresp), .rlast(s_axi_rlast), .rvalid(s_axi_rvalid), .rready(s_axi_rready),
    .awid(s_axi_awid), .awaddr(s_axi_awaddr), .awlen(s_axi_awlen), .awsize(s_axi_awsize), .awburst(s_axi_awburst), .awvalid(s_axi_awvalid), .awready(s_axi_awready),
    .wdata(s_axi_wdata), .wstrb(s_axi_wstrb), .wlast(s_axi_wlast), .wvalid(s_axi_wvalid), .wready(s_axi_wready),
    .bid(s_axi_bid), .bresp(s_axi_bresp), .bvalid(s_axi_bvalid), .bready(s_axi_bready),
    .req, .req_write, .req_line, .req_slot, .req_ready, .read_sent, .read_slot(col_slot), .fill(phy_rddata_valid), .fill_data(phy_rddata),
    .fetch, .fetch_slot, .fetch_data, .fetch_strb, .rd_error, .rd_error_resp, .wr_error, .wr_error_resp, .outstanding
  );

  logic        req_bg;
  logic [1:0]  req_ba;
  logic [15:0] req_row;
  logic [6:0]  req_col;
  mc_map u_map (.clk, .rst_n, .mode(map_mode), .line(req_line), .bg(req_bg), .ba(req_ba), .row(req_row), .col(req_col));

  // Commands ---------------------------------------------------------------------------------------

  logic         run, ending, want, urgent, close, waiting, rested, work, sent_q;
  logic         act, col, col_write, pre, pre_all, refresh;
  logic [2:0]   act_bank, col_bank, pre_bank;
  logic [15:0]  act_row;
  logic [6:0]   col_col;
  logic [1:0]   act_phase, col_phase, pre_phase, refresh_phase;
  logic [7:0]   bank_open;
  logic [127:0] bank_row;
  logic [55:0]  bank_act_wait;
  logic [39:0]  bank_col_wait;
  logic [47:0]  bank_pre_wait;
  logic [5:0]   act_wait0, act_wait1, rd_wait0, rd_wait1, wr_to_pre, wr_to_rd_s, wr_to_rd_l;
  logic [4:0]   wr_wait0, wr_wait1;
  logic [9:0]   refresh_wait;

  mc_sched #(.QDEPTH(DEPTH), .SLOT_W(SLOT_W)) u_sched (
    .clk, .rst_n, .run, .max_pass, .req, .req_write, .req_bank({req_bg, req_ba}), .req_row, .req_col, .req_slot, .req_ready,
    .bank_open, .bank_row, .bank_act_wait, .bank_col_wait, .bank_pre_wait, .act_wait0, .act_wait1, .rd_wait0, .rd_wait1, .wr_wait0, .wr_wait1, .refresh_wait,
    .want, .urgent, .close, .waiting, .rested, .act, .act_bank, .act_row, .act_phase, .col, .col_write, .col_bank, .col_col, .col_slot, .col_phase,
    .pre, .pre_bank, .pre_all, .pre_phase, .refresh, .refresh_phase
  );
  assign read_sent = col && !col_write;

  // The limits that count from the end of the write data
  assign wr_to_pre  = 6'(cwl) + 6'd4 + 6'(twr);
  assign wr_to_rd_s = 6'(cwl) + 6'd4 + 6'(twtr_s);
  assign wr_to_rd_l = 6'(cwl) + 6'd4 + 6'(twtr_l);
  // The blocks of the limits take these sums as they are, so their properties cannot see a wrong one
  ap_sums: assert property (@(posedge clk) rst_n |-> 9'(wr_to_pre) == 9'(cwl) + 9'd4 + 9'(twr) && 9'(wr_to_rd_s) == 9'(cwl) + 9'd4 + 9'(twtr_s)
                            && 9'(wr_to_rd_l) == 9'(cwl) + 9'd4 + 9'(twtr_l));

  for (genvar b = 0; b < 8; b++) begin : g_bank
    logic b_act, b_rd, b_wr, b_pre;
    logic [1:0] b_phase;
    assign b_act   = act && act_bank == 3'(b);
    assign b_rd    = col && !col_write && col_bank == 3'(b);
    assign b_wr    = col && col_write && col_bank == 3'(b);
    assign b_pre   = pre && pre_bank == 3'(b) || pre_all && bank_open[b];
    assign b_phase = b_act ? act_phase : b_pre ? pre_phase : col_phase;
    mc_bank u_bank (
      .clk, .rst_n, .run, .trcd, .trp, .tras, .trtp, .trc, .wr_to_pre, .act(b_act), .rd(b_rd), .wr(b_wr), .pre(b_pre), .phase(b_phase), .act_row,
      .open(bank_open[b]), .row(bank_row[16*b +: 16]), .act_wait(bank_act_wait[7*b +: 7]), .col_wait(bank_col_wait[5*b +: 5]), .pre_wait(bank_pre_wait[6*b +: 6])
    );
  end

  mc_limits u_limits (
    .clk, .rst_n, .run, .trrd_s, .trrd_l, .tfaw, .tccd_l, .trtw, .wr_to_rd_s, .wr_to_rd_l, .trfc, .act, .act_bg(act_bank[2]), .act_phase,
    .rd(col && !col_write), .wr(col && col_write), .col_bg(col_bank[2]), .col_phase, .refresh, .refresh_phase,
    .act_wait0, .act_wait1, .rd_wait0, .rd_wait1, .wr_wait0, .wr_wait1, .refresh_wait
  );

  mc_refresh u_refresh (
    .clk, .rst_n, .enable, .trefi, .postpone, .work, .waiting, .rested, .refresh, .run, .ending, .want, .urgent, .close, .debt, .late
  );

  logic        sw_send;
  logic [1:0]  sw_send_op;
  logic [2:0]  sw_send_bank;
  logic [13:0] sw_send_a;
  mc_init u_init (
    .clk, .rst_n, .start(sw_start), .start_op(sw_op), .start_bank({sw_bg, sw_ba}), .start_a(sw_a), .wait_cycles(sw_wait),
    .send(sw_send), .op(sw_send_op), .bank(sw_send_bank), .a(sw_send_a), .busy(sw_busy)
  );

  mc_dfi #(.SLOT_W(SLOT_W)) u_dfi (
    .clk, .rst_n, .cl, .cwl, .act, .act_bank, .act_row, .act_phase, .col, .col_write, .col_bank, .col_col, .col_slot, .col_phase,
    .pre, .pre_all, .pre_bank, .pre_phase, .refresh, .refresh_phase, .sw_send, .sw_op(sw_send_op), .sw_bank(sw_send_bank), .sw_a(sw_send_a),
    .fetch, .fetch_slot, .fetch_data, .fetch_strb, .phy_cs_n, .phy_act_n, .phy_bg, .phy_ba, .phy_a, .phy_wrdata_en, .phy_wrdata, .phy_wrdata_mask, .phy_rddata_en
  );

  // Status, errors and counters --------------------------------------------------------------------

  // A request waits until its command stands at the PHY interface, one cycle after the choice
  logic busy_q;
  assign work       = outstanding || waiting || sent_q;
  assign busy       = sw_busy || work || ending;
  assign idle_event = busy_q && !busy && !enable;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      sent_q <= 1'b0;
      busy_q <= 1'b0;
    end else begin
      sent_q <= col;
      busy_q <= busy;
    end
  end

  assign axi_error = rd_error || wr_error;
  mc_errlog u_errlog (
    .clk, .rst_n, .rd_error, .rd_resp(rd_error_resp), .rd_id(s_axi_arid), .rd_addr(s_axi_araddr),
    .wr_error, .wr_resp(wr_error_resp), .wr_id(s_axi_awid), .wr_addr(s_axi_awaddr),
    .valid(log_valid), .valid_clear(log_valid_clear), .overflow(log_overflow), .overflow_clear(log_overflow_clear),
    .valid_set(log_valid_set), .overflow_set(log_overflow_set), .write(log_write), .resp(log_resp), .id(log_id), .addr(log_addr)
  );

  mc_stats u_stats (
    .clk, .rst_n, .clear(stat_clear && stat_clear_we), .rd(col && !col_write), .wr(col && col_write), .act, .refresh(refresh || sw_send && sw_send_op == 2'd1), .busy,
    .rd_count(count_rd), .wr_count(count_wr), .act_count(count_act), .refresh_count(count_refresh), .busy_count(count_busy)
  );
endmodule
