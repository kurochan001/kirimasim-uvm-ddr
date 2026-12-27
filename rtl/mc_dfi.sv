// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The PHY interface (section 2.4 of the specification): the commands and the data in their phases.
//
// A command that comes in this cycle stands at the interface in the next one. The slots of its data are counted from
// there. mc_dfi asks for the line of a WRITE one cycle before its first slot, and mc_axi gives it in the same cycle.

module mc_dfi #(
  parameter int unsigned SLOT_W = 4
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic [4:0]        cl,
  input  logic [4:0]        cwl,
  input  logic              act,
  input  logic [2:0]        act_bank,
  input  logic [15:0]       act_row,
  input  logic [1:0]        act_phase,
  input  logic              col,
  input  logic              col_write,
  input  logic [2:0]        col_bank,
  input  logic [6:0]        col_col,
  input  logic [SLOT_W-1:0] col_slot,
  input  logic [1:0]        col_phase,
  input  logic              pre,
  input  logic              pre_all,
  input  logic [2:0]        pre_bank,
  input  logic [1:0]        pre_phase,
  input  logic              refresh,
  input  logic [1:0]        refresh_phase,
  input  logic              sw_send,
  input  logic [1:0]        sw_op,
  input  logic [2:0]        sw_bank,
  input  logic [13:0]       sw_a,
  output logic              fetch,       // the line in this place goes to the PHY, and its place becomes free
  output logic [SLOT_W-1:0] fetch_slot,
  input  logic [127:0]      fetch_data,
  input  logic [15:0]       fetch_strb,
  output logic [3:0]        phy_cs_n,
  output logic [3:0]        phy_act_n,
  output logic [3:0]        phy_bg,
  output logic [7:0]        phy_ba,
  output logic [67:0]       phy_a,
  output logic [3:0]        phy_wrdata_en,
  output logic [127:0]      phy_wrdata,
  output logic [15:0]       phy_wrdata_mask,
  output logic [3:0]        phy_rddata_en
);

  // The commands ----------------------------------------------------------------------------------

  // The bits 16 to 14 of phy_a, except for ACTIVATE
  localparam logic [2:0] MRS = 3'd0, REFRESH = 3'd1, PRECHARGE = 3'd2, WRITE = 3'd4, READ = 3'd5, ZQCL = 3'd6;

  logic [3:0]  cs_n, act_n, bg;
  logic [7:0]  ba;
  logic [67:0] a;
  logic [2:0]  sw_code;

  assign sw_code = sw_op == 2'd0 ? MRS : sw_op == 2'd1 ? REFRESH : sw_op == 2'd2 ? PRECHARGE : ZQCL;

  always_comb begin
    cs_n  = 4'hf;
    act_n = 4'hf;
    bg    = 4'd0;
    ba    = 8'd0;
    a     = 68'd0;
    if (act) begin
      cs_n[act_phase]        = 1'b0;
      act_n[act_phase]       = 1'b0;
      bg[act_phase]          = act_bank[2];
      ba[2*act_phase +: 2]   = act_bank[1:0];
      a[17*act_phase +: 17]  = {1'b0, act_row};
    end
    if (col) begin
      cs_n[col_phase]        = 1'b0;
      bg[col_phase]          = col_bank[2];
      ba[2*col_phase +: 2]   = col_bank[1:0];
      a[17*col_phase +: 17]  = {col_write ? WRITE : READ, 4'b0100, col_col, 3'd0};
    end
    if (pre || pre_all) begin
      cs_n[pre_phase]        = 1'b0;
      bg[pre_phase]          = pre_bank[2];
      ba[2*pre_phase +: 2]   = pre_bank[1:0];
      a[17*pre_phase +: 17]  = {PRECHARGE, 3'd0, pre_all, 10'd0};
    end
    if (refresh) begin
      cs_n[refresh_phase]       = 1'b0;
      a[17*refresh_phase +: 17] = {REFRESH, 14'd0};
    end
    if (sw_send) begin
      cs_n[0]  = 1'b0;
      bg[0]    = sw_bank[2];
      ba[1:0]  = sw_bank[1:0];
      a[16:0]  = {sw_code, sw_a};
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      phy_cs_n  <= 4'hf;
      phy_act_n <= 4'hf;
      phy_bg    <= 4'd0;
      phy_ba    <= 8'd0;
      phy_a     <= 68'd0;
    end else begin
      phy_cs_n  <= cs_n;
      phy_act_n <= act_n;
      phy_bg    <= bg;
      phy_ba    <= ba;
      phy_a     <= a;
    end
  end

  // The slots of the data -------------------------------------------------------------------------

  // Place n of a line is for the data that begins n + 1 cycles after the next one. In place 0 it goes to the registers.
  localparam int unsigned AHEAD = 6;

  logic [4:0]        wr_start, rd_start;
  logic [AHEAD-1:0]  wr_valid_q, rd_valid_q, wr_new, rd_new;
  logic [1:0]        wr_phase_q [AHEAD];
  logic [1:0]        rd_phase_q [AHEAD];
  logic [SLOT_W-1:0] wr_slot_q  [AHEAD];

  assign wr_start   = 5'(col_phase) + cwl;
  assign rd_start   = 5'(col_phase) + cl;
  assign wr_new     = col && col_write ? AHEAD'(1) << (wr_start[4:2] - 3'd1) : '0;
  assign rd_new     = col && !col_write ? AHEAD'(1) << (rd_start[4:2] - 3'd1) : '0;
  assign fetch      = wr_valid_q[0];
  assign fetch_slot = wr_slot_q[0];

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      wr_valid_q <= '0;
      rd_valid_q <= '0;
      for (int n = 0; n < AHEAD; n++) begin
        wr_phase_q[n] <= 2'd0;
        rd_phase_q[n] <= 2'd0;
        wr_slot_q[n]  <= '0;
      end
    end else begin
      wr_valid_q <= (wr_valid_q >> 1) | wr_new;
      rd_valid_q <= (rd_valid_q >> 1) | rd_new;
      for (int n = 0; n < AHEAD; n++) begin
        if (wr_new[n]) begin
          wr_phase_q[n] <= wr_start[1:0];
          wr_slot_q[n]  <= col_slot;
        end else if (n + 1 < AHEAD) begin
          wr_phase_q[n] <= wr_phase_q[(n + 1) % AHEAD];
          wr_slot_q[n]  <= wr_slot_q[(n + 1) % AHEAD];
        end
        if (rd_new[n]) rd_phase_q[n] <= rd_start[1:0];
        else if (n + 1 < AHEAD) rd_phase_q[n] <= rd_phase_q[(n + 1) % AHEAD];
      end
    end
  end

  // A line that begins in phase p has 4 - p quarters in its first cycle and the others in the phases before p of the next one
  logic [1:0]   wr_rest_q, rd_rest_q;   // the number of quarters that are left
  logic [127:0] rest_data_q;
  logic [15:0]  rest_strb_q;
  logic [3:0]   wr_en, rd_en;
  logic [127:0] data;
  logic [15:0]  mask;

  always_comb begin
    wr_en = 4'd0;
    rd_en = 4'd0;
    data  = 128'd0;
    mask  = 16'd0;
    for (int p = 0; p < 4; p++) begin
      if (p < 32'(wr_rest_q)) begin
        wr_en[p]         = 1'b1;
        data[32*p +: 32] = rest_data_q[32*p +: 32];
        mask[4*p +: 4]   = ~rest_strb_q[4*p +: 4];
      end else if (wr_valid_q[0] && p >= 32'(wr_phase_q[0])) begin
        wr_en[p]         = 1'b1;
        data[32*p +: 32] = 32'(fetch_data >> (32 * (p - 32'(wr_phase_q[0]))));
        mask[4*p +: 4]   = ~4'(fetch_strb >> (4 * (p - 32'(wr_phase_q[0]))));
      end
      if (p < 32'(rd_rest_q) || rd_valid_q[0] && p >= 32'(rd_phase_q[0])) rd_en[p] = 1'b1;
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      wr_rest_q       <= 2'd0;
      rd_rest_q       <= 2'd0;
      rest_data_q     <= 128'd0;
      rest_strb_q     <= 16'd0;
      phy_wrdata_en   <= 4'd0;
      phy_rddata_en   <= 4'd0;
      phy_wrdata      <= 128'd0;
      phy_wrdata_mask <= 16'd0;
    end else begin
      wr_rest_q       <= wr_valid_q[0] ? wr_phase_q[0] : 2'd0;
      rd_rest_q       <= rd_valid_q[0] ? rd_phase_q[0] : 2'd0;
      if (wr_valid_q[0]) begin
        rest_data_q   <= fetch_data >> (32 * (4 - 32'(wr_phase_q[0])));
        rest_strb_q   <= fetch_strb >> (4 * (4 - 32'(wr_phase_q[0])));
      end
      phy_wrdata_en   <= wr_en;
      phy_rddata_en   <= rd_en;
      phy_wrdata      <= data;
      phy_wrdata_mask <= mask;
    end
  end

  // Properties -------------------------------------------------------------------------------------

  // The data of two commands never meets
  ap_wr_apart: assert property (@(posedge clk) rst_n && wr_valid_q[0] |-> wr_phase_q[0] >= wr_rest_q);
  ap_rd_apart: assert property (@(posedge clk) rst_n && rd_valid_q[0] |-> rd_phase_q[0] >= rd_rest_q);
  ap_wr_place: assert property (@(posedge clk) rst_n && col && col_write |-> wr_start[4:2] >= 3'd2 && (wr_new & (wr_valid_q >> 1)) == '0);
  ap_rd_place: assert property (@(posedge clk) rst_n && col && !col_write |-> rd_start[4:2] >= 3'd2 && (rd_new & (rd_valid_q >> 1)) == '0);
  // One phase holds one command
  ap_one_each: assert property (@(posedge clk) rst_n |-> 3'(act) + 3'(col) + 3'(pre || pre_all) + 3'(refresh) + 3'(sw_send)
                                == 3'(!cs_n[0]) + 3'(!cs_n[1]) + 3'(!cs_n[2]) + 3'(!cs_n[3]));
endmodule
