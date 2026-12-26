// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Generated from rtl/regs/ddr_mc_regs.toml by scripts/gen_regs.py. Do not edit.
//
// An APB4 completer without wait states. A write takes effect at the rising edge that ends the
// access phase. A refused access gives PSLVERR and changes nothing.

module ddr_mc_regs (
  input  logic        clk,
  input  logic        rst_n,
  input  logic [11:0] paddr,
  input  logic        psel,
  input  logic        penable,
  input  logic        pwrite,
  input  logic [31:0] pwdata,
  input  logic [3:0]  pstrb,
  output logic        pready,
  output logic [31:0] prdata,
  output logic        pslverr,
  output logic        ctrl_enable_o,
  output logic        ctrl_enable_rise_o,
  input  logic        status_busy_i,
  input  logic [3:0]  status_ref_debt_i,
  output logic        pins_reset_n_o,
  output logic        pins_cke_o,
  output logic [13:0] sw_cmd_a_o,
  output logic        sw_cmd_a_we_o,
  output logic [1:0]  sw_cmd_ba_o,
  output logic        sw_cmd_ba_we_o,
  output logic        sw_cmd_bg_o,
  output logic        sw_cmd_bg_we_o,
  output logic [1:0]  sw_cmd_op_o,
  output logic        sw_cmd_op_we_o,
  output logic [11:0] sw_cmd_wait_o,
  output logic        sw_cmd_wait_we_o,
  output logic [7:0]  sched_max_pass_o,
  output logic [1:0]  map_mode_o,
  output logic [1:0]  map_rows_o,
  output logic [12:0] refresh_trefi_o,
  output logic [2:0]  refresh_postpone_o,
  output logic [4:0]  tim0_trcd_o,
  output logic [4:0]  tim0_trp_o,
  output logic [5:0]  tim0_tras_o,
  output logic [3:0]  tim0_trtp_o,
  output logic [6:0]  tim1_trc_o,
  output logic [4:0]  tim1_twr_o,
  output logic [9:0]  tim1_trfc_o,
  output logic [3:0]  tim2_trrd_s_o,
  output logic [3:0]  tim2_trrd_l_o,
  output logic [5:0]  tim2_tfaw_o,
  output logic [3:0]  tim2_tccd_l_o,
  output logic [3:0]  tim3_twtr_s_o,
  output logic [3:0]  tim3_twtr_l_o,
  output logic [4:0]  tim3_trtw_o,
  output logic [4:0]  lat_cl_o,
  output logic [4:0]  lat_cwl_o,
  input  logic        int_status_axi_err_set_i,
  output logic        int_status_axi_err_o,
  output logic        int_status_axi_err_clear_o,
  input  logic        int_status_ref_late_set_i,
  output logic        int_status_ref_late_o,
  output logic        int_status_ref_late_clear_o,
  input  logic        int_status_idle_set_i,
  output logic        int_status_idle_o,
  output logic        int_status_idle_clear_o,
  output logic        int_enable_axi_err_o,
  output logic        int_enable_ref_late_o,
  output logic        int_enable_idle_o,
  input  logic        err_info_valid_set_i,
  output logic        err_info_valid_o,
  output logic        err_info_valid_clear_o,
  input  logic        err_info_overflow_set_i,
  output logic        err_info_overflow_o,
  output logic        err_info_overflow_clear_o,
  input  logic        err_info_write_i,
  input  logic [1:0]  err_info_resp_i,
  input  logic [3:0]  err_info_id_i,
  input  logic [31:0] err_addr_addr_i,
  input  logic [31:0] stat_rd_count_i,
  input  logic [31:0] stat_wr_count_i,
  input  logic [31:0] stat_act_count_i,
  input  logic [31:0] stat_ref_count_i,
  input  logic [31:0] stat_cycles_count_i,
  output logic        stat_clear_clear_o,
  output logic        stat_clear_clear_we_o
);

  logic access, known, refused, write;
  logic [31:0] rdata;
  logic sel_id;
  logic sel_ctrl;
  logic sel_status;
  logic sel_pins;
  logic sel_sw_cmd;
  logic sel_sched;
  logic sel_map;
  logic sel_refresh;
  logic sel_tim0;
  logic sel_tim1;
  logic sel_tim2;
  logic sel_tim3;
  logic sel_lat;
  logic sel_int_status;
  logic sel_int_enable;
  logic sel_err_info;
  logic sel_err_addr;
  logic sel_stat_rd;
  logic sel_stat_wr;
  logic sel_stat_act;
  logic sel_stat_ref;
  logic sel_stat_cycles;
  logic sel_stat_clear;
  logic ctrl_enable_q;
  logic pins_reset_n_q;
  logic pins_cke_q;
  logic [7:0] sched_max_pass_q;
  logic [1:0] map_mode_q;
  logic [1:0] map_rows_q;
  logic [12:0] refresh_trefi_q;
  logic [2:0] refresh_postpone_q;
  logic [4:0] tim0_trcd_q;
  logic [4:0] tim0_trp_q;
  logic [5:0] tim0_tras_q;
  logic [3:0] tim0_trtp_q;
  logic [6:0] tim1_trc_q;
  logic [4:0] tim1_twr_q;
  logic [9:0] tim1_trfc_q;
  logic [3:0] tim2_trrd_s_q;
  logic [3:0] tim2_trrd_l_q;
  logic [5:0] tim2_tfaw_q;
  logic [3:0] tim2_tccd_l_q;
  logic [3:0] tim3_twtr_s_q;
  logic [3:0] tim3_twtr_l_q;
  logic [4:0] tim3_trtw_q;
  logic [4:0] lat_cl_q;
  logic [4:0] lat_cwl_q;
  logic int_status_axi_err_q;
  logic int_status_ref_late_q;
  logic int_status_idle_q;
  logic int_enable_axi_err_q;
  logic int_enable_ref_late_q;
  logic int_enable_idle_q;
  logic err_info_valid_q;
  logic err_info_overflow_q;

  // while CTRL.ENABLE and STATUS.BUSY are 0
  wire cond_idle = ~(ctrl_enable_q | status_busy_i);

  always_comb begin
    sel_id = paddr == 12'h000;
    sel_ctrl = paddr == 12'h004;
    sel_status = paddr == 12'h008;
    sel_pins = paddr == 12'h00c;
    sel_sw_cmd = paddr == 12'h010;
    sel_sched = paddr == 12'h014;
    sel_map = paddr == 12'h018;
    sel_refresh = paddr == 12'h01c;
    sel_tim0 = paddr == 12'h020;
    sel_tim1 = paddr == 12'h024;
    sel_tim2 = paddr == 12'h028;
    sel_tim3 = paddr == 12'h02c;
    sel_lat = paddr == 12'h030;
    sel_int_status = paddr == 12'h040;
    sel_int_enable = paddr == 12'h044;
    sel_err_info = paddr == 12'h048;
    sel_err_addr = paddr == 12'h04c;
    sel_stat_rd = paddr == 12'h050;
    sel_stat_wr = paddr == 12'h054;
    sel_stat_act = paddr == 12'h058;
    sel_stat_ref = paddr == 12'h05c;
    sel_stat_cycles = paddr == 12'h060;
    sel_stat_clear = paddr == 12'h064;
  end

  assign access = psel & penable;
  assign known = sel_id
               | sel_ctrl
               | sel_status
               | sel_pins
               | sel_sw_cmd
               | sel_sched
               | sel_map
               | sel_refresh
               | sel_tim0
               | sel_tim1
               | sel_tim2
               | sel_tim3
               | sel_lat
               | sel_int_status
               | sel_int_enable
               | sel_err_info
               | sel_err_addr
               | sel_stat_rd
               | sel_stat_wr
               | sel_stat_act
               | sel_stat_ref
               | sel_stat_cycles
               | sel_stat_clear;

  // Every byte of a register is written at once.
  always_comb begin
    refused = !known || (pwrite && pstrb != 4'hf);
    if (pwrite && sel_ctrl && ((pwdata[0] && !ctrl_enable_q && !cond_idle))) refused = 1'b1;
    if (pwrite && sel_pins && (!cond_idle)) refused = 1'b1;
    if (pwrite && sel_sw_cmd && (!cond_idle)) refused = 1'b1;
    if (pwrite && sel_sched && (!cond_idle)) refused = 1'b1;
    if (pwrite && sel_map && (!cond_idle || 32'(pwdata[1:0]) > 32'd2 || 32'(pwdata[5:4]) > 32'd2)) refused = 1'b1;
    if (pwrite && sel_refresh && (!cond_idle || 32'(pwdata[12:0]) < 32'd64)) refused = 1'b1;
    if (pwrite && sel_tim0 && (!cond_idle || 32'(pwdata[4:0]) < 32'd4 || 32'(pwdata[12:8]) < 32'd4 || 32'(pwdata[21:16]) < 32'd16 || 32'(pwdata[27:24]) < 32'd4)) refused = 1'b1;
    if (pwrite && sel_tim1 && (!cond_idle || 32'(pwdata[6:0]) < 32'd20 || 32'(pwdata[12:8]) < 32'd8 || 32'(pwdata[25:16]) < 32'd64)) refused = 1'b1;
    if (pwrite && sel_tim2 && (!cond_idle || 32'(pwdata[3:0]) < 32'd4 || 32'(pwdata[7:4]) < 32'd4 || 32'(pwdata[13:8]) < 32'd16 || 32'(pwdata[19:16]) < 32'd4)) refused = 1'b1;
    if (pwrite && sel_tim3 && (!cond_idle || 32'(pwdata[3:0]) < 32'd1 || 32'(pwdata[7:4]) < 32'd1 || 32'(pwdata[12:8]) < 32'd4)) refused = 1'b1;
    if (pwrite && sel_lat && (!cond_idle || 32'(pwdata[4:0]) < 32'd9 || 32'(pwdata[4:0]) > 32'd24 || 32'(pwdata[12:8]) < 32'd9 || 32'(pwdata[12:8]) > 32'd20)) refused = 1'b1;
  end

  assign write   = access & pwrite & ~refused;
  assign pready  = 1'b1;
  assign pslverr = access & refused;
  assign prdata  = (access & ~pwrite & known) ? rdata : 32'h0;

  // Reserved bits and WO fields read as 0.
  always_comb begin
    rdata = 32'h0;
    if (sel_id) rdata[31:16] = 16'hdd40;
    if (sel_id) rdata[15:8] = 8'h1;
    if (sel_id) rdata[7:0] = 8'h0;
    if (sel_ctrl) rdata[0] = ctrl_enable_q;
    if (sel_status) rdata[0] = status_busy_i;
    if (sel_status) rdata[7:4] = status_ref_debt_i;
    if (sel_pins) rdata[0] = pins_reset_n_q;
    if (sel_pins) rdata[1] = pins_cke_q;
    if (sel_sched) rdata[7:0] = sched_max_pass_q;
    if (sel_map) rdata[1:0] = map_mode_q;
    if (sel_map) rdata[5:4] = map_rows_q;
    if (sel_refresh) rdata[12:0] = refresh_trefi_q;
    if (sel_refresh) rdata[18:16] = refresh_postpone_q;
    if (sel_tim0) rdata[4:0] = tim0_trcd_q;
    if (sel_tim0) rdata[12:8] = tim0_trp_q;
    if (sel_tim0) rdata[21:16] = tim0_tras_q;
    if (sel_tim0) rdata[27:24] = tim0_trtp_q;
    if (sel_tim1) rdata[6:0] = tim1_trc_q;
    if (sel_tim1) rdata[12:8] = tim1_twr_q;
    if (sel_tim1) rdata[25:16] = tim1_trfc_q;
    if (sel_tim2) rdata[3:0] = tim2_trrd_s_q;
    if (sel_tim2) rdata[7:4] = tim2_trrd_l_q;
    if (sel_tim2) rdata[13:8] = tim2_tfaw_q;
    if (sel_tim2) rdata[19:16] = tim2_tccd_l_q;
    if (sel_tim3) rdata[3:0] = tim3_twtr_s_q;
    if (sel_tim3) rdata[7:4] = tim3_twtr_l_q;
    if (sel_tim3) rdata[12:8] = tim3_trtw_q;
    if (sel_lat) rdata[4:0] = lat_cl_q;
    if (sel_lat) rdata[12:8] = lat_cwl_q;
    if (sel_int_status) rdata[0] = int_status_axi_err_q;
    if (sel_int_status) rdata[1] = int_status_ref_late_q;
    if (sel_int_status) rdata[2] = int_status_idle_q;
    if (sel_int_enable) rdata[0] = int_enable_axi_err_q;
    if (sel_int_enable) rdata[1] = int_enable_ref_late_q;
    if (sel_int_enable) rdata[2] = int_enable_idle_q;
    if (sel_err_info) rdata[0] = err_info_valid_q;
    if (sel_err_info) rdata[1] = err_info_overflow_q;
    if (sel_err_info) rdata[4] = err_info_write_i;
    if (sel_err_info) rdata[9:8] = err_info_resp_i;
    if (sel_err_info) rdata[15:12] = err_info_id_i;
    if (sel_err_addr) rdata[31:0] = err_addr_addr_i;
    if (sel_stat_rd) rdata[31:0] = stat_rd_count_i;
    if (sel_stat_wr) rdata[31:0] = stat_wr_count_i;
    if (sel_stat_act) rdata[31:0] = stat_act_count_i;
    if (sel_stat_ref) rdata[31:0] = stat_ref_count_i;
    if (sel_stat_cycles) rdata[31:0] = stat_cycles_count_i;
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      ctrl_enable_q <= 1'h0;
      pins_reset_n_q <= 1'h0;
      pins_cke_q <= 1'h0;
      sched_max_pass_q <= 8'h10;
      map_mode_q <= 2'h1;
      map_rows_q <= 2'h2;
      refresh_trefi_q <= 13'h618;
      refresh_postpone_q <= 3'h7;
      tim0_trcd_q <= 5'hb;
      tim0_trp_q <= 5'hb;
      tim0_tras_q <= 6'h1c;
      tim0_trtp_q <= 4'h6;
      tim1_trc_q <= 7'h27;
      tim1_twr_q <= 5'hc;
      tim1_trfc_q <= 10'h118;
      tim2_trrd_s_q <= 4'h5;
      tim2_trrd_l_q <= 4'h6;
      tim2_tfaw_q <= 6'h1c;
      tim2_tccd_l_q <= 4'h5;
      tim3_twtr_s_q <= 4'h2;
      tim3_twtr_l_q <= 4'h6;
      tim3_trtw_q <= 5'h8;
      lat_cl_q <= 5'hb;
      lat_cwl_q <= 5'h9;
      int_status_axi_err_q <= 1'h0;
      int_status_ref_late_q <= 1'h0;
      int_status_idle_q <= 1'h0;
      int_enable_axi_err_q <= 1'h0;
      int_enable_ref_late_q <= 1'h0;
      int_enable_idle_q <= 1'h0;
      err_info_valid_q <= 1'h0;
      err_info_overflow_q <= 1'h0;
    end else begin
      if (write && sel_ctrl) ctrl_enable_q <= pwdata[0];
      if (write && sel_pins) pins_reset_n_q <= pwdata[0];
      if (write && sel_pins) pins_cke_q <= pwdata[1];
      if (write && sel_sched) sched_max_pass_q <= pwdata[7:0];
      if (write && sel_map) map_mode_q <= pwdata[1:0];
      if (write && sel_map) map_rows_q <= pwdata[5:4];
      if (write && sel_refresh) refresh_trefi_q <= pwdata[12:0];
      if (write && sel_refresh) refresh_postpone_q <= pwdata[18:16];
      if (write && sel_tim0) tim0_trcd_q <= pwdata[4:0];
      if (write && sel_tim0) tim0_trp_q <= pwdata[12:8];
      if (write && sel_tim0) tim0_tras_q <= pwdata[21:16];
      if (write && sel_tim0) tim0_trtp_q <= pwdata[27:24];
      if (write && sel_tim1) tim1_trc_q <= pwdata[6:0];
      if (write && sel_tim1) tim1_twr_q <= pwdata[12:8];
      if (write && sel_tim1) tim1_trfc_q <= pwdata[25:16];
      if (write && sel_tim2) tim2_trrd_s_q <= pwdata[3:0];
      if (write && sel_tim2) tim2_trrd_l_q <= pwdata[7:4];
      if (write && sel_tim2) tim2_tfaw_q <= pwdata[13:8];
      if (write && sel_tim2) tim2_tccd_l_q <= pwdata[19:16];
      if (write && sel_tim3) tim3_twtr_s_q <= pwdata[3:0];
      if (write && sel_tim3) tim3_twtr_l_q <= pwdata[7:4];
      if (write && sel_tim3) tim3_trtw_q <= pwdata[12:8];
      if (write && sel_lat) lat_cl_q <= pwdata[4:0];
      if (write && sel_lat) lat_cwl_q <= pwdata[12:8];
      if (int_status_axi_err_set_i) int_status_axi_err_q <= 1'b1;
      else if (write && sel_int_status && pwdata[0]) int_status_axi_err_q <= 1'b0;
      if (int_status_ref_late_set_i) int_status_ref_late_q <= 1'b1;
      else if (write && sel_int_status && pwdata[1]) int_status_ref_late_q <= 1'b0;
      if (int_status_idle_set_i) int_status_idle_q <= 1'b1;
      else if (write && sel_int_status && pwdata[2]) int_status_idle_q <= 1'b0;
      if (write && sel_int_enable) int_enable_axi_err_q <= pwdata[0];
      if (write && sel_int_enable) int_enable_ref_late_q <= pwdata[1];
      if (write && sel_int_enable) int_enable_idle_q <= pwdata[2];
      if (err_info_valid_set_i) err_info_valid_q <= 1'b1;
      else if (write && sel_err_info && pwdata[0]) err_info_valid_q <= 1'b0;
      if (err_info_overflow_set_i) err_info_overflow_q <= 1'b1;
      else if (write && sel_err_info && pwdata[1]) err_info_overflow_q <= 1'b0;
    end
  end

  assign ctrl_enable_o = ctrl_enable_q;
  assign ctrl_enable_rise_o = write & sel_ctrl & pwdata[0] & ~ctrl_enable_q;
  assign pins_reset_n_o = pins_reset_n_q;
  assign pins_cke_o = pins_cke_q;
  assign sw_cmd_a_o = pwdata[13:0];
  assign sw_cmd_a_we_o = write & sel_sw_cmd;
  assign sw_cmd_ba_o = pwdata[15:14];
  assign sw_cmd_ba_we_o = write & sel_sw_cmd;
  assign sw_cmd_bg_o = pwdata[16];
  assign sw_cmd_bg_we_o = write & sel_sw_cmd;
  assign sw_cmd_op_o = pwdata[18:17];
  assign sw_cmd_op_we_o = write & sel_sw_cmd;
  assign sw_cmd_wait_o = pwdata[31:20];
  assign sw_cmd_wait_we_o = write & sel_sw_cmd;
  assign sched_max_pass_o = sched_max_pass_q;
  assign map_mode_o = map_mode_q;
  assign map_rows_o = map_rows_q;
  assign refresh_trefi_o = refresh_trefi_q;
  assign refresh_postpone_o = refresh_postpone_q;
  assign tim0_trcd_o = tim0_trcd_q;
  assign tim0_trp_o = tim0_trp_q;
  assign tim0_tras_o = tim0_tras_q;
  assign tim0_trtp_o = tim0_trtp_q;
  assign tim1_trc_o = tim1_trc_q;
  assign tim1_twr_o = tim1_twr_q;
  assign tim1_trfc_o = tim1_trfc_q;
  assign tim2_trrd_s_o = tim2_trrd_s_q;
  assign tim2_trrd_l_o = tim2_trrd_l_q;
  assign tim2_tfaw_o = tim2_tfaw_q;
  assign tim2_tccd_l_o = tim2_tccd_l_q;
  assign tim3_twtr_s_o = tim3_twtr_s_q;
  assign tim3_twtr_l_o = tim3_twtr_l_q;
  assign tim3_trtw_o = tim3_trtw_q;
  assign lat_cl_o = lat_cl_q;
  assign lat_cwl_o = lat_cwl_q;
  assign int_status_axi_err_o = int_status_axi_err_q;
  assign int_status_axi_err_clear_o = write & sel_int_status & pwdata[0];
  assign int_status_ref_late_o = int_status_ref_late_q;
  assign int_status_ref_late_clear_o = write & sel_int_status & pwdata[1];
  assign int_status_idle_o = int_status_idle_q;
  assign int_status_idle_clear_o = write & sel_int_status & pwdata[2];
  assign int_enable_axi_err_o = int_enable_axi_err_q;
  assign int_enable_ref_late_o = int_enable_ref_late_q;
  assign int_enable_idle_o = int_enable_idle_q;
  assign err_info_valid_o = err_info_valid_q;
  assign err_info_valid_clear_o = write & sel_err_info & pwdata[0];
  assign err_info_overflow_o = err_info_overflow_q;
  assign err_info_overflow_clear_o = write & sel_err_info & pwdata[1];
  assign stat_clear_clear_o = pwdata[0];
  assign stat_clear_clear_we_o = write & sel_stat_clear;

  // Properties -------------------------------------------------------------------------------------

  // The writes that take effect on the bits that a 1 clears. A set wins over a clear in the same cycle.
  logic to_int_status;
  assign to_int_status = psel && penable && pwrite && !pslverr && paddr == 12'h040;
  logic to_err_info;
  assign to_err_info = psel && penable && pwrite && !pslverr && paddr == 12'h048;

  ap_int_status_axi_err_set: assert property (@(posedge clk) rst_n && int_status_axi_err_set_i |=> !rst_n || int_status_axi_err_o);
  ap_int_status_axi_err_clear: assert property (@(posedge clk) rst_n && !int_status_axi_err_set_i && to_int_status && pwdata[0] |=> !rst_n || !int_status_axi_err_o);
  ap_int_status_axi_err_kept: assert property (@(posedge clk) rst_n && !int_status_axi_err_set_i && !(to_int_status && pwdata[0]) |=> !rst_n || int_status_axi_err_o == $past(int_status_axi_err_o));
  cp_int_status_axi_err_both: cover property (@(posedge clk) rst_n && int_status_axi_err_set_i && to_int_status && pwdata[0]);
  ap_int_status_ref_late_set: assert property (@(posedge clk) rst_n && int_status_ref_late_set_i |=> !rst_n || int_status_ref_late_o);
  ap_int_status_ref_late_clear: assert property (@(posedge clk) rst_n && !int_status_ref_late_set_i && to_int_status && pwdata[1] |=> !rst_n || !int_status_ref_late_o);
  ap_int_status_ref_late_kept: assert property (@(posedge clk) rst_n && !int_status_ref_late_set_i && !(to_int_status && pwdata[1]) |=> !rst_n || int_status_ref_late_o == $past(int_status_ref_late_o));
  cp_int_status_ref_late_both: cover property (@(posedge clk) rst_n && int_status_ref_late_set_i && to_int_status && pwdata[1]);
  ap_int_status_idle_set: assert property (@(posedge clk) rst_n && int_status_idle_set_i |=> !rst_n || int_status_idle_o);
  ap_int_status_idle_clear: assert property (@(posedge clk) rst_n && !int_status_idle_set_i && to_int_status && pwdata[2] |=> !rst_n || !int_status_idle_o);
  ap_int_status_idle_kept: assert property (@(posedge clk) rst_n && !int_status_idle_set_i && !(to_int_status && pwdata[2]) |=> !rst_n || int_status_idle_o == $past(int_status_idle_o));
  cp_int_status_idle_both: cover property (@(posedge clk) rst_n && int_status_idle_set_i && to_int_status && pwdata[2]);

  ap_err_info_valid_set: assert property (@(posedge clk) rst_n && err_info_valid_set_i |=> !rst_n || err_info_valid_o);
  ap_err_info_valid_clear: assert property (@(posedge clk) rst_n && !err_info_valid_set_i && to_err_info && pwdata[0] |=> !rst_n || !err_info_valid_o);
  ap_err_info_valid_kept: assert property (@(posedge clk) rst_n && !err_info_valid_set_i && !(to_err_info && pwdata[0]) |=> !rst_n || err_info_valid_o == $past(err_info_valid_o));
  cp_err_info_valid_both: cover property (@(posedge clk) rst_n && err_info_valid_set_i && to_err_info && pwdata[0]);
  ap_err_info_overflow_set: assert property (@(posedge clk) rst_n && err_info_overflow_set_i |=> !rst_n || err_info_overflow_o);
  ap_err_info_overflow_clear: assert property (@(posedge clk) rst_n && !err_info_overflow_set_i && to_err_info && pwdata[1] |=> !rst_n || !err_info_overflow_o);
  ap_err_info_overflow_kept: assert property (@(posedge clk) rst_n && !err_info_overflow_set_i && !(to_err_info && pwdata[1]) |=> !rst_n || err_info_overflow_o == $past(err_info_overflow_o));
  cp_err_info_overflow_both: cover property (@(posedge clk) rst_n && err_info_overflow_set_i && to_err_info && pwdata[1]);

  // A formal checker starts from any state, so the first sample has to be in reset.
  logic started_q = 1'b0;
  always_ff @(posedge clk) started_q <= 1'b1;
  am_reset: assume property (@(posedge clk) !started_q |-> !rst_n);
endmodule
