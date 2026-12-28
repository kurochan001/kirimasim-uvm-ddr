// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The limits of time between the banks (section 5.7 of the specification): TRRD_S, TRRD_L, TFAW, TCCD_L and 4,
// TRTW, CWL + 4 + TWTR_S and TWTR_L, and TRFC.
//
// The waits count slots as in mc_bank: a command may go in phase p when its wait is at most p. The number at the
// end of a name is a bank group. While run is 0 there is no command, and software may change the limits. The waits run
// on meanwhile: the next enable may come so soon that the last commands still hold back the first ones. A wait keeps
// the limit of the time of its command.

module mc_limits (
  input  logic       clk,
  input  logic       rst_n,
  input  logic       run,
  input  logic [3:0] trrd_s,
  input  logic [3:0] trrd_l,
  input  logic [5:0] tfaw,
  input  logic [3:0] tccd_l,
  input  logic [4:0] trtw,
  input  logic [5:0] wr_to_rd_s,  // CWL + 4 + TWTR_S
  input  logic [5:0] wr_to_rd_l,  // CWL + 4 + TWTR_L
  input  logic [9:0] trfc,
  input  logic       act,
  input  logic       act_bg,
  input  logic [1:0] act_phase,
  input  logic       rd,
  input  logic       wr,
  input  logic       col_bg,
  input  logic [1:0] col_phase,
  input  logic       refresh,
  input  logic [1:0] refresh_phase,
  output logic [5:0] act_wait0,
  output logic [5:0] act_wait1,
  output logic [5:0] rd_wait0,
  output logic [5:0] rd_wait1,
  output logic [4:0] wr_wait0,
  output logic [4:0] wr_wait1,
  output logic [9:0] refresh_wait  // from a REFRESH to every command
);

  logic [3:0] rrd0_q, rrd1_q, rrd0_left, rrd1_left, rrd0_new, rrd1_new;
  logic [5:0] faw1_q, faw2_q, faw3_q, faw4_q, faw1_left, faw2_left, faw3_left, faw4_left;
  logic [5:0] rd0_q, rd1_q, rd0_left, rd1_left, rd0_new, rd1_new;
  logic [4:0] wr0_q, wr1_q, wr0_left, wr1_left, wr0_new, wr1_new;
  logic [9:0] refresh_q, refresh_left;

  assign act_wait0    = 6'(rrd0_q) > faw4_q ? 6'(rrd0_q) : faw4_q;
  assign act_wait1    = 6'(rrd1_q) > faw4_q ? 6'(rrd1_q) : faw4_q;
  assign rd_wait0     = rd0_q;
  assign rd_wait1     = rd1_q;
  assign wr_wait0     = wr0_q;
  assign wr_wait1     = wr1_q;
  assign refresh_wait = refresh_q;

  // What is left of a wait in the next cycle
  assign rrd0_left    = rrd0_q > 4'd4 ? rrd0_q - 4'd4 : 4'd0;
  assign rrd1_left    = rrd1_q > 4'd4 ? rrd1_q - 4'd4 : 4'd0;
  assign faw1_left    = faw1_q > 6'd4 ? faw1_q - 6'd4 : 6'd0;
  assign faw2_left    = faw2_q > 6'd4 ? faw2_q - 6'd4 : 6'd0;
  assign faw3_left    = faw3_q > 6'd4 ? faw3_q - 6'd4 : 6'd0;
  assign faw4_left    = faw4_q > 6'd4 ? faw4_q - 6'd4 : 6'd0;
  assign rd0_left     = rd0_q > 6'd4 ? rd0_q - 6'd4 : 6'd0;
  assign rd1_left     = rd1_q > 6'd4 ? rd1_q - 6'd4 : 6'd0;
  assign wr0_left     = wr0_q > 5'd4 ? wr0_q - 5'd4 : 5'd0;
  assign wr1_left     = wr1_q > 5'd4 ? wr1_q - 5'd4 : 5'd0;
  assign refresh_left = refresh_q > 10'd4 ? refresh_q - 10'd4 : 10'd0;

  // What a command of this cycle asks for. The distance of 4 between two column commands of different groups
  // leaves the phase of the first one.
  assign rrd0_new = act ? 4'(act_phase) + (act_bg ? trrd_s : trrd_l) - 4'd4 : 4'd0;
  assign rrd1_new = act ? 4'(act_phase) + (act_bg ? trrd_l : trrd_s) - 4'd4 : 4'd0;
  assign rd0_new  = rd ? 6'(col_phase) + (col_bg ? 6'd0 : 6'(tccd_l) - 6'd4)
                  : wr ? 6'(col_phase) + (col_bg ? wr_to_rd_s : wr_to_rd_l) - 6'd4 : 6'd0;
  assign rd1_new  = rd ? 6'(col_phase) + (col_bg ? 6'(tccd_l) - 6'd4 : 6'd0)
                  : wr ? 6'(col_phase) + (col_bg ? wr_to_rd_l : wr_to_rd_s) - 6'd4 : 6'd0;
  assign wr0_new  = rd ? 5'(col_phase) + trtw - 5'd4
                  : wr ? 5'(col_phase) + (col_bg ? 5'd0 : 5'(tccd_l) - 5'd4) : 5'd0;
  assign wr1_new  = rd ? 5'(col_phase) + trtw - 5'd4
                  : wr ? 5'(col_phase) + (col_bg ? 5'(tccd_l) - 5'd4 : 5'd0) : 5'd0;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      rrd0_q    <= 4'd0;
      rrd1_q    <= 4'd0;
      faw1_q    <= 6'd0;
      faw2_q    <= 6'd0;
      faw3_q    <= 6'd0;
      faw4_q    <= 6'd0;
      rd0_q     <= 6'd0;
      rd1_q     <= 6'd0;
      wr0_q     <= 5'd0;
      wr1_q     <= 5'd0;
      refresh_q <= 10'd0;
    end else begin
      rrd0_q    <= rrd0_new > rrd0_left ? rrd0_new : rrd0_left;
      rrd1_q    <= rrd1_new > rrd1_left ? rrd1_new : rrd1_left;
      // The waits after the last four ACTIVATE commands. The oldest of them holds the next one back.
      faw1_q    <= act ? 6'(act_phase) + tfaw - 6'd4 : faw1_left;
      faw2_q    <= act ? faw1_left : faw2_left;
      faw3_q    <= act ? faw2_left : faw3_left;
      faw4_q    <= act ? faw3_left : faw4_left;
      rd0_q     <= rd0_new > rd0_left ? rd0_new : rd0_left;
      rd1_q     <= rd1_new > rd1_left ? rd1_new : rd1_left;
      wr0_q     <= wr0_new > wr0_left ? wr0_new : wr0_left;
      wr1_q     <= wr1_new > wr1_left ? wr1_new : wr1_left;
      refresh_q <= refresh ? 10'(refresh_phase) + trfc - 10'd4 : refresh_left;
    end
  end

  // Properties -------------------------------------------------------------------------------------

  // How many slots ago each command came, counted from phase 0 of this cycle, as in mc_bank: the last ACTIVATE,
  // READ and WRITE of each group, the last four ACTIVATE commands of both, and the last REFRESH. The names with _q at the
  // end are the limits of the cycle before, which hold for all these commands: a change of the limits makes them forgotten in
  // the cycle after it. From then on ap_runs_down says that the waits they left do not end early.
  logic [3:0] from_act0_q, from_act1_q;
  logic [5:0] act1_q, act2_q, act3_q, act4_q, act1_older, act2_older, act3_older, act4_older;
  logic [4:0] from_rd0_q, from_rd1_q;
  logic [5:0] from_wr0_q, from_wr1_q;
  logic [9:0] from_refresh_q;
  logic        run_q, changed;
  logic [44:0] cfg, cfg_q;
  logic [5:0]  old_left_q, old_left;   // what the longest wait from before the last change has left
  logic [3:0]  trrd_s_q, trrd_l_q, tccd_l_q;
  logic [4:0]  trtw_q;
  logic [5:0]  tfaw_q, wr_to_rd_s_q, wr_to_rd_l_q;
  logic [9:0]  trfc_q;

  assign cfg = {trrd_s, trrd_l, tfaw, tccd_l, trtw, wr_to_rd_s, wr_to_rd_l, trfc};
  assign trrd_s_q     = cfg_q[44:41];
  assign trrd_l_q     = cfg_q[40:37];
  assign tfaw_q       = cfg_q[36:31];
  assign tccd_l_q     = cfg_q[30:27];
  assign trtw_q       = cfg_q[26:22];
  assign wr_to_rd_s_q = cfg_q[21:16];
  assign wr_to_rd_l_q = cfg_q[15:10];
  assign trfc_q       = cfg_q[9:0];
  assign changed    = cfg != cfg_q;
  assign act1_older = changed || act1_q > 6'd59 ? 6'd63 : act1_q + 6'd4;
  assign act2_older = changed || act2_q > 6'd59 ? 6'd63 : act2_q + 6'd4;
  assign act3_older = changed || act3_q > 6'd59 ? 6'd63 : act3_q + 6'd4;
  assign act4_older = changed || act4_q > 6'd59 ? 6'd63 : act4_q + 6'd4;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      from_act0_q    <= 4'd15;
      from_act1_q    <= 4'd15;
      act1_q         <= 6'd63;
      act2_q         <= 6'd63;
      act3_q         <= 6'd63;
      act4_q         <= 6'd63;
      from_rd0_q     <= 5'd31;
      from_rd1_q     <= 5'd31;
      from_wr0_q     <= 6'd63;
      from_wr1_q     <= 6'd63;
      from_refresh_q <= 10'd1023;
    end else begin
      from_act0_q    <= act && !act_bg ? 4'd4 - 4'(act_phase) : changed || from_act0_q > 4'd11 ? 4'd15 : from_act0_q + 4'd4;
      from_act1_q    <= act && act_bg ? 4'd4 - 4'(act_phase) : changed || from_act1_q > 4'd11 ? 4'd15 : from_act1_q + 4'd4;
      act1_q         <= act ? 6'd4 - 6'(act_phase) : act1_older;
      act2_q         <= act ? act1_older : act2_older;
      act3_q         <= act ? act2_older : act3_older;
      act4_q         <= act ? act3_older : act4_older;
      from_rd0_q     <= rd && !col_bg ? 5'd4 - 5'(col_phase) : changed || from_rd0_q > 5'd27 ? 5'd31 : from_rd0_q + 5'd4;
      from_rd1_q     <= rd && col_bg ? 5'd4 - 5'(col_phase) : changed || from_rd1_q > 5'd27 ? 5'd31 : from_rd1_q + 5'd4;
      from_wr0_q     <= wr && !col_bg ? 6'd4 - 6'(col_phase) : changed || from_wr0_q > 6'd59 ? 6'd63 : from_wr0_q + 6'd4;
      from_wr1_q     <= wr && col_bg ? 6'd4 - 6'(col_phase) : changed || from_wr1_q > 6'd59 ? 6'd63 : from_wr1_q + 6'd4;
      from_refresh_q <= refresh ? 10'd4 - 10'(refresh_phase) : changed || from_refresh_q > 10'd1019 ? 10'd1023 : from_refresh_q + 10'd4;
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      run_q    <= 1'b0;
      cfg_q    <= 45'd0;
      old_left_q <= 6'd0;
    end else begin
      run_q    <= run;
      cfg_q    <= cfg;
      old_left_q <= old_left > 6'd4 ? old_left - 6'd4 : 6'd0;
    end
  end

  always_comb begin
    old_left = old_left_q;
    if (changed) begin
      old_left = faw1_q > faw2_q ? faw1_q : faw2_q;
      if (faw3_q > old_left) old_left = faw3_q;
      if (act_wait0 > old_left) old_left = act_wait0;
      if (act_wait1 > old_left) old_left = act_wait1;
      if (rd_wait0 > old_left) old_left = rd_wait0;
      if (rd_wait1 > old_left) old_left = rd_wait1;
      if (6'(wr_wait0) > old_left) old_left = 6'(wr_wait0);
      if (6'(wr_wait1) > old_left) old_left = 6'(wr_wait1);
    end
  end

  // The contract with the scheduler and with the registers, in terms of the ports, as in mc_bank
  am_one: assume property (@(posedge clk) rst_n |-> !(rd && wr) && !(refresh && (act || rd || wr)));
  am_run: assume property (@(posedge clk) rst_n && (act || rd || wr || refresh) |-> run);
  am_rest: assume property (@(posedge clk) rst_n && !run |-> refresh_wait == 10'd0);
  am_act: assume property (@(posedge clk) rst_n && act |-> (act_bg ? act_wait1 : act_wait0) <= 6'(act_phase) && refresh_wait <= 10'(act_phase));
  am_rd: assume property (@(posedge clk) rst_n && rd |-> (col_bg ? rd_wait1 : rd_wait0) <= 6'(col_phase) && refresh_wait <= 10'(col_phase));
  am_wr: assume property (@(posedge clk) rst_n && wr |-> (col_bg ? wr_wait1 : wr_wait0) <= 5'(col_phase) && refresh_wait <= 10'(col_phase));
  am_refresh: assume property (@(posedge clk) rst_n && refresh |-> refresh_wait <= 10'(refresh_phase));
  am_range: assume property (@(posedge clk) rst_n && run |-> trrd_s >= 4'd4 && trrd_l >= 4'd4 && tfaw >= 6'd16 && tccd_l >= 4'd4 && trtw >= 5'd4
                             && wr_to_rd_s >= 6'd14 && wr_to_rd_s <= 6'd39 && wr_to_rd_l >= 6'd14 && wr_to_rd_l <= 6'd39 && trfc >= 10'd64);
  am_kept: assume property (@(posedge clk) rst_n && run && run_q |-> cfg == cfg_q);

  // No command comes before its limit. For an ACTIVATE two waits count, and act_exact says that the port shows the longer one,
  // also when the limits have changed.
  logic trrd_kept, tfaw_kept, tccd_kept, trtw_kept, twtr_kept, trfc_kept, window_kept;
  assign trrd_kept = 7'(from_act0_q) + 7'(rrd0_q) >= 7'(trrd_l_q) && 7'(from_act1_q) + 7'(rrd0_q) >= 7'(trrd_s_q)
                  && 7'(from_act1_q) + 7'(rrd1_q) >= 7'(trrd_l_q) && 7'(from_act0_q) + 7'(rrd1_q) >= 7'(trrd_s_q);
  assign tfaw_kept = 7'(act4_q) + 7'(faw4_q) >= 7'(tfaw_q);
  assign tccd_kept = 7'(from_rd0_q) + 7'(rd_wait0) >= 7'(tccd_l_q) && 7'(from_rd1_q) + 7'(rd_wait0) >= 7'd4
                  && 7'(from_rd1_q) + 7'(rd_wait1) >= 7'(tccd_l_q) && 7'(from_rd0_q) + 7'(rd_wait1) >= 7'd4
                  && 7'(from_wr0_q) + 7'(wr_wait0) >= 7'(tccd_l_q) && 7'(from_wr1_q) + 7'(wr_wait0) >= 7'd4
                  && 7'(from_wr1_q) + 7'(wr_wait1) >= 7'(tccd_l_q) && 7'(from_wr0_q) + 7'(wr_wait1) >= 7'd4;
  assign trtw_kept = 7'(from_rd0_q) + 7'(wr_wait0) >= 7'(trtw_q) && 7'(from_rd1_q) + 7'(wr_wait0) >= 7'(trtw_q)
                  && 7'(from_rd0_q) + 7'(wr_wait1) >= 7'(trtw_q) && 7'(from_rd1_q) + 7'(wr_wait1) >= 7'(trtw_q);
  assign twtr_kept = 7'(from_wr0_q) + 7'(rd_wait0) >= 7'(wr_to_rd_l_q) && 7'(from_wr1_q) + 7'(rd_wait0) >= 7'(wr_to_rd_s_q)
                  && 7'(from_wr1_q) + 7'(rd_wait1) >= 7'(wr_to_rd_l_q) && 7'(from_wr0_q) + 7'(rd_wait1) >= 7'(wr_to_rd_s_q);
  assign trfc_kept = 11'(from_refresh_q) + 11'(refresh_wait) >= 11'(trfc_q);
  // The three younger ACTIVATE commands of the window, which hold back later ones
  assign window_kept = 7'(act1_q) + 7'(faw1_q) >= 7'(tfaw_q) && 7'(act2_q) + 7'(faw2_q) >= 7'(tfaw_q) && 7'(act3_q) + 7'(faw3_q) >= 7'(tfaw_q);

  // No wait is longer than a limit that asks for it. One from before the last change of the limits is not longer than the
  // longest of them.
  logic act_exact, rd_exact, wr_exact, other_exact;
  assign act_exact = act_wait0 >= 6'(rrd0_q) && act_wait0 >= faw4_q && (act_wait0 == 6'(rrd0_q) || act_wait0 == faw4_q)
                  && act_wait1 >= 6'(rrd1_q) && act_wait1 >= faw4_q && (act_wait1 == 6'(rrd1_q) || act_wait1 == faw4_q)
                  && (6'(rrd0_q) <= old_left_q || 7'(from_act0_q) + 7'(rrd0_q) == 7'(trrd_l_q) || 7'(from_act1_q) + 7'(rrd0_q) == 7'(trrd_s_q))
                  && (6'(rrd1_q) <= old_left_q || 7'(from_act1_q) + 7'(rrd1_q) == 7'(trrd_l_q) || 7'(from_act0_q) + 7'(rrd1_q) == 7'(trrd_s_q));
  assign rd_exact = (rd_wait0 <= old_left_q || 7'(from_rd0_q) + 7'(rd_wait0) == 7'(tccd_l_q) || 7'(from_rd1_q) + 7'(rd_wait0) == 7'd4
                     || 7'(from_wr0_q) + 7'(rd_wait0) == 7'(wr_to_rd_l_q) || 7'(from_wr1_q) + 7'(rd_wait0) == 7'(wr_to_rd_s_q))
                 && (rd_wait1 <= old_left_q || 7'(from_rd1_q) + 7'(rd_wait1) == 7'(tccd_l_q) || 7'(from_rd0_q) + 7'(rd_wait1) == 7'd4
                     || 7'(from_wr1_q) + 7'(rd_wait1) == 7'(wr_to_rd_l_q) || 7'(from_wr0_q) + 7'(rd_wait1) == 7'(wr_to_rd_s_q));
  assign wr_exact = (6'(wr_wait0) <= old_left_q || 7'(from_wr0_q) + 7'(wr_wait0) == 7'(tccd_l_q) || 7'(from_wr1_q) + 7'(wr_wait0) == 7'd4
                     || 7'(from_rd0_q) + 7'(wr_wait0) == 7'(trtw_q) || 7'(from_rd1_q) + 7'(wr_wait0) == 7'(trtw_q))
                 && (6'(wr_wait1) <= old_left_q || 7'(from_wr1_q) + 7'(wr_wait1) == 7'(tccd_l_q) || 7'(from_wr0_q) + 7'(wr_wait1) == 7'd4
                     || 7'(from_rd0_q) + 7'(wr_wait1) == 7'(trtw_q) || 7'(from_rd1_q) + 7'(wr_wait1) == 7'(trtw_q));
  assign other_exact = (faw1_q <= old_left_q || 7'(act1_q) + 7'(faw1_q) == 7'(tfaw_q)) && (faw2_q <= old_left_q || 7'(act2_q) + 7'(faw2_q) == 7'(tfaw_q))
                    && (faw3_q <= old_left_q || 7'(act3_q) + 7'(faw3_q) == 7'(tfaw_q)) && (faw4_q <= old_left_q || 7'(act4_q) + 7'(faw4_q) == 7'(tfaw_q))
                    && (refresh_wait == 10'd0 || 11'(from_refresh_q) + 11'(refresh_wait) == 11'(trfc_q));

  ap_trrd: assert property (@(posedge clk) rst_n |-> trrd_kept);
  ap_tfaw: assert property (@(posedge clk) rst_n |-> tfaw_kept);
  ap_tccd: assert property (@(posedge clk) rst_n |-> tccd_kept);
  ap_trtw: assert property (@(posedge clk) rst_n |-> trtw_kept);
  ap_twtr: assert property (@(posedge clk) rst_n |-> twtr_kept);
  ap_trfc: assert property (@(posedge clk) rst_n |-> trfc_kept);
  ap_exact: assert property (@(posedge clk) rst_n |-> act_exact && rd_exact && wr_exact && other_exact);

  // No wait loses more than the 4 slots of a cycle, whether the block runs or not and whatever happens to the limits. An
  // ACTIVATE moves the window on by one command.
  ap_runs_down: assert property (@(posedge clk) rst_n |=> !rst_n
    || 7'(rrd0_q) + 7'd4 >= 7'($past(rrd0_q)) && 7'(rrd1_q) + 7'd4 >= 7'($past(rrd1_q))
    && 7'(rd_wait0) + 7'd4 >= 7'($past(rd_wait0)) && 7'(rd_wait1) + 7'd4 >= 7'($past(rd_wait1))
    && 7'(wr_wait0) + 7'd4 >= 7'($past(wr_wait0)) && 7'(wr_wait1) + 7'd4 >= 7'($past(wr_wait1))
    && 7'(faw4_q) + 7'd4 >= 7'($past(act ? faw3_q : faw4_q)) && 7'(faw3_q) + 7'd4 >= 7'($past(act ? faw2_q : faw3_q))
    && 7'(faw2_q) + 7'd4 >= 7'($past(act ? faw1_q : faw2_q)) && 7'(faw1_q) + 7'd4 >= 7'($past(act ? 6'd0 : faw1_q)));

  // The first sample is in reset or in any state that fits, as in mc_bank
  logic started_q = 1'b0;
  logic from_reset_q = 1'b0;
  logic sound;
  assign sound = trrd_kept && tfaw_kept && tccd_kept && trtw_kept && twtr_kept && trfc_kept && window_kept
              && act_exact && rd_exact && wr_exact && other_exact && (run_q || refresh_wait == 10'd0);
  always_ff @(posedge clk) started_q <= 1'b1;
  always_ff @(posedge clk) if (!rst_n) from_reset_q <= 1'b1;
  am_first: assume property (@(posedge clk) !started_q |-> !rst_n || sound);
  ap_sound: assert property (@(posedge clk) rst_n && started_q |-> sound);

  // Limits that are met exactly. One set of short limits keeps the way there short.
  logic tight;
  assign tight = trrd_s == 4'd4 && trrd_l == 4'd6 && tfaw == 6'd17 && tccd_l == 4'd5 && trtw == 5'd5 && wr_to_rd_s == 6'd14 && wr_to_rd_l == 6'd15 && trfc == 10'd64;
  cp_trrd: cover property (@(posedge clk) rst_n && from_reset_q && tight && act && !act_bg && act_phase != 2'd0 && from_act0_q + 4'(act_phase) == trrd_l && trrd_l > trrd_s);
  cp_tfaw: cover property (@(posedge clk) rst_n && from_reset_q && tight && act && act_phase != 2'd0 && act4_q + 6'(act_phase) == tfaw && 6'(act_bg ? rrd1_q : rrd0_q) < 6'(act_phase));
  cp_tccd: cover property (@(posedge clk) rst_n && from_reset_q && tight && rd && col_bg && col_phase != 2'd0 && 6'(from_rd1_q) + 6'(col_phase) == 6'(tccd_l) && tccd_l > 4'd4);
  cp_trtw: cover property (@(posedge clk) rst_n && from_reset_q && tight && wr && col_phase != 2'd0 && from_rd0_q + 5'(col_phase) == trtw);
  cp_twtr: cover property (@(posedge clk) rst_n && from_reset_q && tight && rd && !col_bg && col_phase != 2'd0 && from_wr0_q + 6'(col_phase) == wr_to_rd_l && wr_to_rd_l > wr_to_rd_s);
endmodule
