// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The refreshes that are due (section 5.8 of the specification), and the end of the work after CTRL.ENABLE has
// become 0 (section 5.1).
//
// The scheduler closes the banks and sends the REFRESH commands. This block counts, and tells the scheduler when
// to do so. run is 1 from the first cycle with enable at 1 until the work after its fall has ended.

module mc_refresh (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        enable,     // CTRL.ENABLE
  input  logic [12:0] trefi,
  input  logic [2:0]  postpone,
  input  logic        work,       // a burst is outstanding or a request waits
  input  logic        waiting,    // a request waits
  input  logic        rested,     // all banks are closed, and no limit is under way
  input  logic        refresh,    // the scheduler sends a REFRESH
  output logic        run,
  output logic        ending,     // enable has become 0, and the work has not ended
  output logic        want,       // the scheduler shall close all banks and send a REFRESH
  output logic        urgent,     // it shall send nothing else
  output logic        close,      // it shall close all banks, because the work ends
  output logic [3:0]  debt,
  output logic        late        // the debt becomes 9
);

  logic        after_q;           // enable was 1, and the work has not ended since
  logic        counting, tick, paid, added;
  logic [12:0] count_q;
  logic [3:0]  debt_q;

  assign run      = enable || after_q;
  assign ending   = after_q && !enable;
  assign close    = ending && !work;
  assign counting = run && !close;
  assign tick     = counting && count_q == trefi - 13'd1;
  assign paid     = refresh && debt_q != 4'd0;
  assign added    = tick && !paid && debt_q != 4'd9;
  assign late     = tick && !paid && debt_q == 4'd8;
  assign urgent   = debt_q > 4'(postpone);
  assign want     = debt_q != 4'd0 && (urgent || !waiting);
  assign debt     = debt_q;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      after_q <= 1'b0;
      count_q <= 13'd0;
      debt_q  <= 4'd0;
    end else begin
      after_q <= enable || after_q && !(close && rested && debt_q == 4'd0);
      if (!run || tick) count_q <= 13'd0;
      else if (counting) count_q <= count_q + 13'd1;
      if (!run) debt_q <= 4'd0;
      else if (added) debt_q <= debt_q + 4'd1;
      else if (paid && !tick) debt_q <= debt_q - 4'd1;
    end
  end

  // Properties -------------------------------------------------------------------------------------

  // An account of the refreshes since the start: those that became due, those sent and those lost, modulo 16
  logic [3:0]  due_q, sent_q, lost_q;
  logic        run_q, enable_q;
  logic [12:0] age_q;    // the cycles since the start or since the last interval ended, without those after the end of the work
  logic [15:0] cfg, cfg_q;
  logic        lost;

  assign cfg  = {trefi, postpone};
  assign lost = tick && !refresh && debt_q == 4'd9;

  always_ff @(posedge clk) begin
    if (!rst_n || !run) begin
      age_q  <= 13'd0;
      due_q  <= 4'd0;
      sent_q <= 4'd0;
      lost_q <= 4'd0;
    end else begin
      age_q  <= tick ? 13'd0 : age_q + 13'(!close);
      due_q  <= due_q + 4'(tick);
      sent_q <= sent_q + 4'(refresh);
      lost_q <= lost_q + 4'(lost);
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      run_q    <= 1'b0;
      enable_q <= 1'b0;
      cfg_q    <= 16'd0;
    end else begin
      run_q    <= run;
      enable_q <= enable;
      cfg_q    <= cfg;
    end
  end

  // The contract with the scheduler, with the registers and with the bursts: a REFRESH pays a debt, and enable becomes
  // 1 only after the work has ended.
  am_refresh: assume property (@(posedge clk) rst_n && refresh |-> run && debt_q != 4'd0);
  am_start: assume property (@(posedge clk) rst_n && enable && !enable_q |-> !run_q);
  am_range: assume property (@(posedge clk) rst_n && run |-> trefi >= 13'd2);
  am_kept: assume property (@(posedge clk) rst_n && run && run_q |-> cfg == cfg_q);
  am_work: assume property (@(posedge clk) rst_n && waiting |-> work);

  ap_interval: assert property (@(posedge clk) rst_n && run |-> age_q < trefi && tick == (!close && age_q == trefi - 13'd1));
  ap_account: assert property (@(posedge clk) rst_n && run |-> debt == due_q - sent_q - lost_q);
  ap_most: assert property (@(posedge clk) rst_n |-> debt <= 4'd9);
  ap_due: assert property (@(posedge clk) rst_n && want |-> debt != 4'd0);
  ap_urgent: assert property (@(posedge clk) rst_n |-> urgent == (debt > 4'(postpone)));
  ap_same_edge: assert property (@(posedge clk) rst_n && tick && refresh |=> !rst_n || debt == $past(debt));
  ap_grows: assert property (@(posedge clk) rst_n && tick && !refresh && debt_q != 4'd9 |=> !rst_n || debt == $past(debt) + 4'd1);
  ap_falls: assert property (@(posedge clk) rst_n && refresh && !tick |=> !rst_n || debt == $past(debt) - 4'd1);
  ap_late: assert property (@(posedge clk) rst_n |-> late == (tick && !refresh && debt_q == 4'd8));
  ap_new: assert property (@(posedge clk) rst_n && run && !run_q |-> debt == 4'd0 && count_q == 13'd0);
  ap_no_end: assert property (@(posedge clk) rst_n && run && (enable || work || !rested || debt != 4'd0) |=> !rst_n || run);

  // The first sample is in reset or in any state that fits, as in mc_bank
  logic started_q = 1'b0;
  logic from_reset_q = 1'b0;
  logic sound;
  assign sound = debt_q <= 4'd9 && (!run || count_q < trefi && count_q == age_q && debt_q == due_q - sent_q - lost_q)
              && (run_q || debt_q == 4'd0 && count_q == 13'd0 && age_q == 13'd0 && due_q == 4'd0 && sent_q == 4'd0 && lost_q == 4'd0) && (run_q || !after_q);
  always_ff @(posedge clk) started_q <= 1'b1;
  always_ff @(posedge clk) if (!rst_n) from_reset_q <= 1'b1;
  am_first: assume property (@(posedge clk) !started_q |-> !rst_n || sound);
  ap_sound: assert property (@(posedge clk) rst_n && started_q |-> sound);

  // The shortest interval keeps the way to these cases short.
  logic tight;
  assign tight = trefi == 13'd2 && postpone == 3'd0;
  cp_lost: cover property (@(posedge clk) rst_n && from_reset_q && tight && lost_q == 4'd1 && debt_q == 4'd8);
  cp_both_at_nine: cover property (@(posedge clk) rst_n && from_reset_q && tight && tick && refresh && debt_q == 4'd9);
  cp_both_below: cover property (@(posedge clk) rst_n && from_reset_q && tight && tick && refresh && debt_q != 4'd9);
  cp_ended: cover property (@(posedge clk) rst_n && from_reset_q && tight && !run && run_q && sent_q == 4'd2);
endmodule
