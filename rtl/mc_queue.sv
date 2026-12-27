// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The requests that wait, the oldest one at place 0 (sections 5.5 and 5.6 of the specification).
//
// A request enters behind all others, and that is the order of section 5.5. The scheduler takes one out of any
// place, and the younger ones move up. ready is 1 for a request that no older one to the same line stands before.
// passed is, for each place, the number of younger requests that went before its request. No request has been passed
// more often than the oldest one, because whoever passes a request also passes all older ones.

module mc_queue #(
  parameter int unsigned QDEPTH = 4,
  parameter int unsigned SLOT_W = 4
) (
  input  logic                     clk,
  input  logic                     rst_n,
  input  logic                     push,
  input  logic                     push_write,
  input  logic [2:0]               push_bank,   // bank group and bank address
  input  logic [15:0]              push_row,
  input  logic [6:0]               push_col,
  input  logic [SLOT_W-1:0]        push_slot,   // the place of the data in the buffer
  output logic                     full,
  input  logic [QDEPTH-1:0]        pop,         // the request that gets its command, at most one
  output logic [QDEPTH-1:0]        valid,
  output logic [QDEPTH-1:0]        ready,
  output logic [QDEPTH-1:0]        write,
  output logic [3*QDEPTH-1:0]      bank,
  output logic [16*QDEPTH-1:0]     row,
  output logic [7*QDEPTH-1:0]      col,
  output logic [SLOT_W*QDEPTH-1:0] slot,
  output logic [8*QDEPTH-1:0]      passed
);

  localparam int unsigned W = 27 + SLOT_W;

  // The entries stand in one vector each, not in a memory, so that a counterexample can give them start values
  logic [W*QDEPTH-1:0] entry_q;
  logic [8*QDEPTH-1:0] passed_q;
  logic [QDEPTH-1:0]   valid_q, stays, moves, free;

  assign valid   = valid_q;
  assign full    = valid_q[QDEPTH-1];
  assign passed  = passed_q;

  // The requests stand without a gap. moves is 1 for a place that takes the request behind it, and free for the
  // place of a new request.
  assign stays = |pop ? valid_q >> 1 : valid_q;
  assign free  = ~stays & ((stays << 1) | QDEPTH'(1));

  for (genvar i = 0; i < QDEPTH; i++) begin : g_place
    assign moves[i] = |pop[i:0];
    assign {write[i], bank[3*i +: 3], row[16*i +: 16], col[7*i +: 7], slot[SLOT_W*i +: SLOT_W]} = entry_q[W*i +: W];

    always_comb begin
      ready[i] = valid_q[i];
      for (int j = 0; j < i; j++) if (entry_q[W*j+SLOT_W +: 26] == entry_q[W*i+SLOT_W +: 26]) ready[i] = 1'b0;
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      valid_q  <= '0;
      entry_q  <= '0;
      passed_q <= '0;
    end else begin
      valid_q <= push ? stays | free : stays;
      for (int i = 0; i < QDEPTH; i++) begin
        if (push && free[i]) begin
          entry_q[W*i +: W]  <= {push_write, push_bank, push_row, push_col, push_slot};
          passed_q[8*i +: 8] <= 8'd0;
        end else if (moves[i]) begin
          if (i + 1 < QDEPTH) begin
            entry_q[W*i +: W]  <= entry_q[W*((i + 1) % QDEPTH) +: W];
            passed_q[8*i +: 8] <= passed_q[8*((i + 1) % QDEPTH) +: 8];
          end
        end else if (|pop) begin
          passed_q[8*i +: 8] <= passed_q[8*i +: 8] + 8'd1;
        end
      end
    end
  end

  // Properties -------------------------------------------------------------------------------------

  // The requests as the ports show them. The properties look at these, and not at the vectors behind them.
  logic [W*QDEPTH-1:0] shown;
  for (genvar i = 0; i < QDEPTH; i++) begin : g_shown
    assign shown[W*i +: W] = {write[i], bank[3*i +: 3], row[16*i +: 16], col[7*i +: 7], slot[SLOT_W*i +: SLOT_W]};
  end

  // One request is watched from its push to its pop: its place and what it holds. pick_q chooses it. Nothing depends on
  // pick_q, and its first value is free for the formal checkers, so any request can be the one.
  logic              watch_q;
  logic              pick_q = 1'b0;
  logic [QDEPTH-1:0] place_q;
  logic [W-1:0]      seen_q;
  logic              taken, older;
  logic [W-1:0]      popped, now;

  always_comb begin
    popped = '0;
    now    = '0;
    for (int i = 0; i < QDEPTH; i++) begin
      if (pop[i]) popped = shown[W*i +: W];
      if (place_q[i]) now = shown[W*i +: W];
    end
  end
  assign taken  = |(pop & place_q);
  assign older  = |(pop & (place_q - 1'b1));
  always_ff @(posedge clk) pick_q <= !pick_q;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      watch_q <= 1'b0;
      place_q <= '0;
      seen_q  <= '0;
    end else if (!watch_q || taken) begin
      watch_q <= push && pick_q;
      place_q <= free;
      seen_q  <= {push_write, push_bank, push_row, push_col, push_slot};
    end else if (older) begin
      place_q <= place_q >> 1;
    end
  end

  // Every new request stands at its place in the next cycle as it came, and it has not been passed
  logic              new_q, new_right;
  logic [QDEPTH-1:0] new_place_q;
  logic [W-1:0]      new_entry_q, new_now;
  logic [7:0]        new_passed;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      new_q       <= 1'b0;
      new_place_q <= '0;
      new_entry_q <= '0;
    end else begin
      new_q       <= push;
      new_place_q <= free;
      new_entry_q <= {push_write, push_bank, push_row, push_col, push_slot};
    end
  end
  always_comb begin
    new_now    = '0;
    new_passed = 8'd0;
    for (int i = 0; i < QDEPTH; i++) if (new_place_q[i]) begin
      new_now    = shown[W*i +: W];
      new_passed = passed[8*i +: 8];
    end
  end
  // The newest request has the last place
  assign new_right = !new_q || new_place_q == (valid & ~(valid >> 1)) && new_now == new_entry_q && new_passed == 8'd0;

  // The number of requests, from the pushes and the pops alone
  logic [7:0] count_q, count;
  always_ff @(posedge clk) begin
    if (!rst_n) count_q <= 8'd0;
    else count_q <= count_q + 8'(push) - 8'(|pop);
  end
  always_comb begin
    count = 8'd0;
    for (int i = 0; i < QDEPTH; i++) count = count + 8'(valid[i]);
  end

  // What holds in every cycle after a reset. The first sample is in reset or in any state with it, and ap_sound shows
  // that every cycle keeps it, so the results hold after any number of cycles.
  logic no_gap, in_order, watch_right, sound;
  logic started_q = 1'b0;
  logic from_reset_q = 1'b0;

  always_comb begin
    in_order = 1'b1;
    for (int i = 1; i < QDEPTH; i++) if (valid[i] && passed[8*i +: 8] > passed[8*(i-1) +: 8]) in_order = 1'b0;
  end
  assign no_gap      = (valid & (valid + 1'b1)) == '0;
  assign watch_right = !watch_q || (place_q & (place_q - 1'b1)) == '0 && (valid & place_q) != '0 && now == seen_q;
  assign sound       = no_gap && in_order && watch_right && new_right && count == count_q;

  always_ff @(posedge clk) started_q <= 1'b1;
  always_ff @(posedge clk) if (!rst_n) from_reset_q <= 1'b1;
  am_first: assume property (@(posedge clk) !started_q |-> !rst_n || sound);
  ap_sound: assert property (@(posedge clk) rst_n && started_q |-> sound);

  am_push: assume property (@(posedge clk) rst_n && push |-> !full);
  am_pop: assume property (@(posedge clk) rst_n |-> (pop & ~ready) == '0 && (pop & (pop - 1'b1)) == '0);
  am_passed: assume property (@(posedge clk) rst_n && |pop && !pop[0] |-> passed[7:0] != 8'hff);

  ap_count: assert property (@(posedge clk) rst_n |-> count == count_q);
  ap_new: assert property (@(posedge clk) rst_n |-> new_right);
  ap_no_gap: assert property (@(posedge clk) rst_n |-> no_gap);
  ap_oldest_most: assert property (@(posedge clk) rst_n |-> in_order);
  ap_kept: assert property (@(posedge clk) rst_n && watch_q |-> |(valid & place_q) && now == seen_q);
  ap_line_order: assert property (@(posedge clk) rst_n && watch_q && |pop && !taken && !older |-> popped[W-2:SLOT_W] != seen_q[W-2:SLOT_W]);
  ap_oldest_ready: assert property (@(posedge clk) rst_n && valid[0] |-> ready[0]);

  cp_full: cover property (@(posedge clk) rst_n && from_reset_q && full && !ready[QDEPTH-1]);
  cp_from_middle: cover property (@(posedge clk) rst_n && from_reset_q && push && pop[1] && valid[2]);
  cp_same_line: cover property (@(posedge clk) rst_n && from_reset_q && watch_q && |pop && !taken && older && popped[W-2:SLOT_W] == seen_q[W-2:SLOT_W]);
endmodule
