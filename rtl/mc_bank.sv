// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// One bank of the DRAM: whether it is open, its row, and the limits of time that belong to it alone
// (section 5.7 of the specification): TRCD, TRP, TRAS, TRTP, TRC, and CWL + 4 + TWR.
//
// A wait is a number of slots, counted from phase 0 of this cycle. A command may go in phase p when its
// wait is at most p. A command in phase p with the limit L leaves the wait p + L - 4 for the next cycle,
// and each cycle takes 4 away. Every limit is at least 4, so one bank gets one command in a cycle.
//
// run is 1 while the block sends commands of its own. It becomes 0 only when the bank is closed and TRC and TRP
// are over (section 5.1 of the specification). So no limit is under way then, and software may change them.

module mc_bank (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        run,
  input  logic [4:0]  trcd,
  input  logic [4:0]  trp,
  input  logic [5:0]  tras,
  input  logic [3:0]  trtp,
  input  logic [6:0]  trc,
  input  logic [5:0]  wr_to_pre,   // CWL + 4 + TWR
  input  logic        act,
  input  logic        rd,
  input  logic        wr,
  input  logic        pre,
  input  logic [1:0]  phase,       // of the command
  input  logic [15:0] act_row,
  output logic        open,
  output logic [15:0] row,
  output logic [6:0]  act_wait,
  output logic [4:0]  col_wait,
  output logic [5:0]  pre_wait
);

  logic        open_q;
  logic [15:0] row_q;
  logic [6:0]  act_wait_q, act_left, act_new;
  logic [4:0]  col_wait_q, col_left, col_new;
  logic [5:0]  pre_wait_q, pre_left, pre_new;

  assign open     = open_q;
  assign row      = row_q;
  assign act_wait = act_wait_q;
  assign col_wait = col_wait_q;
  assign pre_wait = pre_wait_q;

  // What is left of a wait in the next cycle
  assign act_left = act_wait_q > 7'd4 ? act_wait_q - 7'd4 : 7'd0;
  assign col_left = col_wait_q > 5'd4 ? col_wait_q - 5'd4 : 5'd0;
  assign pre_left = pre_wait_q > 6'd4 ? pre_wait_q - 6'd4 : 6'd0;

  // What a command of this cycle asks for. The sums may wrap on the way, and the results fit.
  assign act_new = act ? 7'(phase) + trc - 7'd4 : pre ? 7'(phase) + 7'(trp) - 7'd4 : 7'd0;
  assign col_new = act ? 5'(phase) + trcd - 5'd4 : 5'd0;
  assign pre_new = act ? 6'(phase) + tras - 6'd4
                 : rd  ? 6'(phase) + 6'(trtp) - 6'd4
                 : wr  ? 6'(phase) + wr_to_pre - 6'd4 : 6'd0;

  always_ff @(posedge clk) begin
    if (!rst_n || !run) begin
      open_q     <= 1'b0;
      row_q      <= 16'd0;
      act_wait_q <= 7'd0;
      col_wait_q <= 5'd0;
      pre_wait_q <= 6'd0;
    end else begin
      if (act) begin
        open_q <= 1'b1;
        row_q  <= act_row;
      end else if (pre) begin
        open_q <= 1'b0;
      end
      act_wait_q <= act_new > act_left ? act_new : act_left;
      col_wait_q <= col_new > col_left ? col_new : col_left;
      pre_wait_q <= pre_new > pre_left ? pre_new : pre_left;
    end
  end

  // Properties -------------------------------------------------------------------------------------

  // How many slots ago each command came, counted from phase 0 of this cycle. The counts go up and stop
  // at a value above every limit, which also stands for a command that never came. A limit L is kept when the count and the wait together make L.
  logic [7:0] from_act_q;
  logic [5:0] from_pre_q;
  logic [4:0] from_rd_q;
  logic [6:0] from_wr_q;
  logic        run_q;
  logic [32:0] cfg, cfg_q;

  assign cfg = {trcd, trp, tras, trtp, trc, wr_to_pre};

  always_ff @(posedge clk) begin
    if (!rst_n || !run) begin
      from_act_q <= 8'd255;
      from_pre_q <= 6'd63;
      from_rd_q  <= 5'd31;
      from_wr_q  <= 7'd127;
    end else begin
      from_act_q <= act ? 8'd4 - 8'(phase) : from_act_q > 8'd251 ? 8'd255 : from_act_q + 8'd4;
      from_pre_q <= pre ? 6'd4 - 6'(phase) : from_pre_q > 6'd59 ? 6'd63 : from_pre_q + 6'd4;
      from_rd_q  <= rd ? 5'd4 - 5'(phase) : from_rd_q > 5'd27 ? 5'd31 : from_rd_q + 5'd4;
      from_wr_q  <= wr ? 7'd4 - 7'(phase) : from_wr_q > 7'd123 ? 7'd127 : from_wr_q + 7'd4;
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      run_q <= 1'b0;
      cfg_q <= 33'd0;
    end else begin
      run_q <= run;
      cfg_q <= cfg;
    end
  end

  // The contract with the scheduler and with the registers. It and the limits below look at the ports, as the scheduler does.
  am_one: assume property (@(posedge clk) rst_n |-> !(act && rd) && !(act && wr) && !(act && pre) && !(rd && wr) && !(rd && pre) && !(wr && pre));
  am_run: assume property (@(posedge clk) rst_n && (act || rd || wr || pre) |-> run);
  am_rest: assume property (@(posedge clk) rst_n && !run |-> !open && act_wait == 7'd0);
  am_act: assume property (@(posedge clk) rst_n && act |-> !open && act_wait <= 7'(phase));
  am_col: assume property (@(posedge clk) rst_n && (rd || wr) |-> open && col_wait <= 5'(phase));
  am_pre: assume property (@(posedge clk) rst_n && pre |-> open && pre_wait <= 6'(phase));
  am_range: assume property (@(posedge clk) rst_n && run |-> trcd >= 5'd4 && trp >= 5'd4 && tras >= 6'd16 && trtp >= 4'd4 && trc >= 7'd20 && wr_to_pre >= 6'd21);
  am_kept: assume property (@(posedge clk) rst_n && run && run_q |-> cfg == cfg_q);

  // No command comes before its limit
  logic trcd_kept, tras_kept, trc_kept, trp_kept, trtp_kept, twr_kept;
  assign trcd_kept = 9'(from_act_q) + 9'(col_wait) >= 9'(trcd);
  assign tras_kept = 9'(from_act_q) + 9'(pre_wait) >= 9'(tras);
  assign trc_kept  = 9'(from_act_q) + 9'(act_wait) >= 9'(trc);
  assign trp_kept  = 9'(from_pre_q) + 9'(act_wait) >= 9'(trp);
  assign trtp_kept = 9'(from_rd_q) + 9'(pre_wait) >= 9'(trtp);
  assign twr_kept  = 9'(from_wr_q) + 9'(pre_wait) >= 9'(wr_to_pre);

  // No wait is longer than the limit that asks for it
  logic act_exact, col_exact, pre_exact;
  assign act_exact = act_wait == 7'd0 || 9'(from_act_q) + 9'(act_wait) == 9'(trc) || 9'(from_pre_q) + 9'(act_wait) == 9'(trp);
  assign col_exact = col_wait == 5'd0 || 9'(from_act_q) + 9'(col_wait) == 9'(trcd);
  assign pre_exact = pre_wait == 6'd0 || 9'(from_act_q) + 9'(pre_wait) == 9'(tras) || 9'(from_rd_q) + 9'(pre_wait) == 9'(trtp)
                   || 9'(from_wr_q) + 9'(pre_wait) == 9'(wr_to_pre);

  ap_trcd: assert property (@(posedge clk) rst_n && run |-> trcd_kept);
  ap_tras: assert property (@(posedge clk) rst_n && run |-> tras_kept);
  ap_trc: assert property (@(posedge clk) rst_n && run |-> trc_kept);
  ap_trp: assert property (@(posedge clk) rst_n && run |-> trp_kept);
  ap_trtp: assert property (@(posedge clk) rst_n && run |-> trtp_kept);
  ap_twr: assert property (@(posedge clk) rst_n && run |-> twr_kept);
  ap_exact: assert property (@(posedge clk) rst_n && run |-> act_exact && col_exact && pre_exact);
  ap_open: assert property (@(posedge clk) rst_n && act |=> !rst_n || open && row == $past(act_row));
  ap_closed: assert property (@(posedge clk) rst_n && (pre || !run) |=> !rst_n || !open);
  ap_state_kept: assert property (@(posedge clk) rst_n && run && !act && !pre |=> !rst_n || open == $past(open) && row == $past(row));

  // The first sample is in reset, or in any state in which the counts and the waits agree. ap_sound shows that a
  // reset leads into these states and that every cycle keeps them, so the results hold after any number of cycles.
  logic started_q = 1'b0;
  logic from_reset_q = 1'b0;
  logic sound;
  assign sound = !run || trcd_kept && tras_kept && trc_kept && trp_kept && trtp_kept && twr_kept && act_exact && col_exact && pre_exact;
  always_ff @(posedge clk) started_q <= 1'b1;
  always_ff @(posedge clk) if (!rst_n) from_reset_q <= 1'b1;
  am_first: assume property (@(posedge clk) !started_q |-> !rst_n || sound);
  ap_sound: assert property (@(posedge clk) rst_n && started_q |-> sound);

  // Each limit is met exactly in each phase, while all others would have let the command go earlier. CWL + 4 + TWR is at most 55.
  logic counts;
  assign counts = from_reset_q && wr_to_pre <= 6'd55;
  logic [8:0] act_far, pre_far, rd_far, wr_far;     // how many slots before the command of this cycle each one came
  assign act_far = 9'(from_act_q) + 9'(phase);
  assign pre_far = 9'(from_pre_q) + 9'(phase);
  assign rd_far  = 9'(from_rd_q) + 9'(phase);
  assign wr_far  = 9'(from_wr_q) + 9'(phase);

  logic trcd_met, trc_met, trp_met, tras_met, trtp_met, twr_met;
  assign trcd_met = (rd || wr) && act_far == 9'(trcd);
  assign trc_met  = act && act_far == 9'(trc) && pre_far > 9'(trp);
  assign trp_met  = act && pre_far == 9'(trp) && act_far > 9'(trc);
  assign tras_met = pre && act_far == 9'(tras) && rd_far > 9'(trtp) && wr_far > 9'(wr_to_pre);
  assign trtp_met = pre && rd_far == 9'(trtp) && act_far > 9'(tras) && wr_far > 9'(wr_to_pre);
  assign twr_met  = pre && wr_far == 9'(wr_to_pre) && act_far > 9'(tras) && rd_far > 9'(trtp);

  cp_trcd_0: cover property (@(posedge clk) rst_n && counts && trcd_met && phase == 2'd0);
  cp_trcd_1: cover property (@(posedge clk) rst_n && counts && trcd_met && phase == 2'd1);
  cp_trcd_2: cover property (@(posedge clk) rst_n && counts && trcd_met && phase == 2'd2);
  cp_trcd_3: cover property (@(posedge clk) rst_n && counts && trcd_met && phase == 2'd3);
  cp_trc_0: cover property (@(posedge clk) rst_n && counts && trc_met && phase == 2'd0);
  cp_trc_1: cover property (@(posedge clk) rst_n && counts && trc_met && phase == 2'd1);
  cp_trc_2: cover property (@(posedge clk) rst_n && counts && trc_met && phase == 2'd2);
  cp_trc_3: cover property (@(posedge clk) rst_n && counts && trc_met && phase == 2'd3);
  cp_trp_0: cover property (@(posedge clk) rst_n && counts && trp_met && phase == 2'd0);
  cp_trp_1: cover property (@(posedge clk) rst_n && counts && trp_met && phase == 2'd1);
  cp_trp_2: cover property (@(posedge clk) rst_n && counts && trp_met && phase == 2'd2);
  cp_trp_3: cover property (@(posedge clk) rst_n && counts && trp_met && phase == 2'd3);
  cp_tras_0: cover property (@(posedge clk) rst_n && counts && tras_met && phase == 2'd0);
  cp_tras_1: cover property (@(posedge clk) rst_n && counts && tras_met && phase == 2'd1);
  cp_tras_2: cover property (@(posedge clk) rst_n && counts && tras_met && phase == 2'd2);
  cp_tras_3: cover property (@(posedge clk) rst_n && counts && tras_met && phase == 2'd3);
  cp_trtp_0: cover property (@(posedge clk) rst_n && counts && trtp_met && phase == 2'd0);
  cp_trtp_1: cover property (@(posedge clk) rst_n && counts && trtp_met && phase == 2'd1);
  cp_trtp_2: cover property (@(posedge clk) rst_n && counts && trtp_met && phase == 2'd2);
  cp_trtp_3: cover property (@(posedge clk) rst_n && counts && trtp_met && phase == 2'd3);
  cp_twr_0: cover property (@(posedge clk) rst_n && counts && twr_met && phase == 2'd0);
  cp_twr_1: cover property (@(posedge clk) rst_n && counts && twr_met && phase == 2'd1);
  cp_twr_2: cover property (@(posedge clk) rst_n && counts && twr_met && phase == 2'd2);
  cp_twr_3: cover property (@(posedge clk) rst_n && counts && twr_met && phase == 2'd3);
endmodule
