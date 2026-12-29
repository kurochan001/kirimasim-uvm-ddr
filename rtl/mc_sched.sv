// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The choice of the commands (sections 5.6 and 5.8 of the specification).
//
// In each cycle the block sends at most one READ or WRITE, one ACTIVATE and one PRECHARGE, in different phases, or
// one PRECHARGE of all banks, or one REFRESH. A command goes in the first phase that its waits allow. When this
// phase is taken, the READ or WRITE goes before the ACTIVATE, and the ACTIVATE before the PRECHARGE. Two commands
// between which section 5.7 has a limit never go in one cycle, because every limit is at least 4.
//
// - READ and WRITE: the oldest request whose row is open. While one of the direction of the last command is left,
//   the other direction waits, because each change costs time on the data pins.
// - When the oldest request has been passed max_pass times, no other request gets its READ or WRITE before it.
// - ACTIVATE: for the oldest request of a closed bank. So a row is never opened in vain: nobody asks for another
//   row of this bank before the request has been served.
// - PRECHARGE: when the oldest request of a bank needs another row, and no request to the open row waits or may go.
// - REFRESH: see mc_refresh. Once the banks are closed for it, it comes before anything else.

module mc_sched #(
  parameter int unsigned QDEPTH = 4,
  parameter int unsigned SLOT_W = 4
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              run,
  input  logic [7:0]        max_pass,
  input  logic              req,
  input  logic              req_write,
  input  logic [2:0]        req_bank,
  input  logic [15:0]       req_row,
  input  logic [6:0]        req_col,
  input  logic [SLOT_W-1:0] req_slot,
  output logic              req_ready,
  input  logic [7:0]        bank_open,      // from the eight mc_bank, bank 0 in the lowest bits
  input  logic [127:0]      bank_row,
  input  logic [55:0]       bank_act_wait,
  input  logic [39:0]       bank_col_wait,
  input  logic [47:0]       bank_pre_wait,
  input  logic [5:0]        act_wait0,      // from mc_limits
  input  logic [5:0]        act_wait1,
  input  logic [5:0]        rd_wait0,
  input  logic [5:0]        rd_wait1,
  input  logic [4:0]        wr_wait0,
  input  logic [4:0]        wr_wait1,
  input  logic [9:0]        refresh_wait,
  input  logic              want,           // from mc_refresh
  input  logic              urgent,
  input  logic              close,
  output logic              waiting,        // a request waits
  output logic              rested,         // all banks are closed, and no limit is under way
  output logic              act,
  output logic [2:0]        act_bank,
  output logic [15:0]       act_row,
  output logic [1:0]        act_phase,
  output logic              col,            // a READ or a WRITE
  output logic              col_write,
  output logic [2:0]        col_bank,
  output logic [6:0]        col_col,
  output logic [SLOT_W-1:0] col_slot,
  output logic [1:0]        col_phase,
  output logic              pre,            // of one bank
  output logic [2:0]        pre_bank,
  output logic              pre_all,
  output logic [1:0]        pre_phase,
  output logic              refresh,
  output logic [1:0]        refresh_phase
);

  logic                     full, stop, stay, only_oldest;
  logic                     write_q;     // the direction of the last READ or WRITE
  logic                     closing_q;   // the banks are closed for a REFRESH that has not come yet
  logic [8*QDEPTH-1:0]      passed;
  logic [QDEPTH-1:0]        valid, ready, write, pop;
  logic [3*QDEPTH-1:0]      bank;
  logic [16*QDEPTH-1:0]     row;
  logic [7*QDEPTH-1:0]      column;
  logic [SLOT_W*QDEPTH-1:0] slot;

  mc_queue #(.QDEPTH(QDEPTH), .SLOT_W(SLOT_W)) u_queue (
    .clk, .rst_n, .push(req && req_ready), .push_write(req_write), .push_bank(req_bank), .push_row(req_row), .push_col(req_col), .push_slot(req_slot),
    .full, .pop, .valid, .ready, .write, .bank, .row, .col(column), .slot, .passed
  );

  assign req_ready   = !full;
  assign waiting     = |valid;
  assign only_oldest = passed[7:0] >= max_pass;
  assign stop        = urgent || closing_q;

  // What each request needs ------------------------------------------------------------------------

  logic [QDEPTH-1:0] open, hit, first, may, row_left;
  logic [6:0] act_need [QDEPTH];
  logic [5:0] col_need [QDEPTH];
  logic [5:0] pre_need [QDEPTH];

  for (genvar i = 0; i < QDEPTH; i++) begin : g_request
    logic [2:0] b;
    logic [5:0] wait_act, wait_col;
    logic [6:0] own_act;
    logic [5:0] own_col;

    assign b           = bank[3*i +: 3];
    assign open[i]     = bank_open[b];
    assign hit[i]      = valid[i] && open[i] && bank_row[16*b +: 16] == row[16*i +: 16];
    assign may[i]      = hit[i] && ready[i] && (i == 0 || !only_oldest);
    assign wait_act    = b[2] ? act_wait1 : act_wait0;
    assign wait_col    = write[i] ? 6'(b[2] ? wr_wait1 : wr_wait0) : b[2] ? rd_wait1 : rd_wait0;
    assign own_act     = bank_act_wait[7*b +: 7];
    assign own_col     = 6'(bank_col_wait[5*b +: 5]);
    assign act_need[i] = refresh_wait > 10'd3 ? 7'd127 : own_act > 7'(wait_act) ? own_act : 7'(wait_act);
    assign col_need[i] = own_col > wait_col ? own_col : wait_col;
    assign pre_need[i] = bank_pre_wait[6*b +: 6];

    // first: the oldest request of its bank. row_left: a request to the open row of the bank waits.
    always_comb begin
      first[i]    = valid[i];
      row_left[i] = 1'b0;
      for (int j = 0; j < QDEPTH; j++) begin
        if (j < i && valid[j] && bank[3*j +: 3] == b) first[i] = 1'b0;
        if (hit[j] && bank[3*j +: 3] == b) row_left[i] = 1'b1;
      end
    end
  end

  // The choice -------------------------------------------------------------------------------------

  logic       col_found, act_found, pre_found;
  logic [3:0] act_free, pre_free;
  logic [1:0] act_first, pre_first;

  assign stay = |(may & ~(write ^ {QDEPTH{write_q}}));

  always_comb begin
    col_found = 1'b0;
    pop       = '0;
    col_write = 1'b0;
    col_bank  = 3'd0;
    col_col   = 7'd0;
    col_slot  = '0;
    col_phase = 2'd0;
    for (int i = QDEPTH - 1; i >= 0; i--) begin
      if (may[i] && !stop && col_need[i] <= 6'd3 && (write[i] == write_q || !stay)) begin
        col_found = 1'b1;
        pop       = QDEPTH'(1) << i;
        col_write = write[i];
        col_bank  = bank[3*i +: 3];
        col_col   = column[7*i +: 7];
        col_slot  = slot[SLOT_W*i +: SLOT_W];
        col_phase = col_need[i][1:0];
      end
    end
  end
  assign col = col_found;

  always_comb begin
    act_found = 1'b0;
    act_bank  = 3'd0;
    act_row   = 16'd0;
    act_first = 2'd0;
    for (int i = QDEPTH - 1; i >= 0; i--) begin
      if (first[i] && !open[i] && !stop && act_need[i] <= 7'd3) begin
        act_found = 1'b1;
        act_bank  = bank[3*i +: 3];
        act_row   = row[16*i +: 16];
        act_first = refresh_wait[1:0] > act_need[i][1:0] ? refresh_wait[1:0] : act_need[i][1:0];
      end
    end
  end
  assign act_free  = (4'hf << act_first) & ~(col ? 4'h1 << col_phase : 4'h0);
  assign act_phase = act_free[0] ? 2'd0 : act_free[1] ? 2'd1 : act_free[2] ? 2'd2 : 2'd3;
  assign act       = act_found && act_free != 4'h0;

  // One bank, for a request, or all of them before a REFRESH and at the end of the work
  logic       one_found, shut;
  logic [2:0] one_bank;
  logic [1:0] one_first;
  logic [5:0] pre_most;
  logic [6:0] act_most;

  always_comb begin
    one_found = 1'b0;
    one_bank  = 3'd0;
    one_first = 2'd0;
    for (int i = QDEPTH - 1; i >= 0; i--) begin
      if (first[i] && open[i] && !hit[i] && (!row_left[i] || i == 0 && only_oldest) && !stop && pre_need[i] <= 6'd3) begin
        one_found = 1'b1;
        one_bank  = bank[3*i +: 3];
        one_first = pre_need[i][1:0];
      end
    end
    pre_most = 6'd0;
    act_most = 7'd0;
    for (int b = 0; b < 8; b++) begin
      if (bank_pre_wait[6*b +: 6] > pre_most) pre_most = bank_pre_wait[6*b +: 6];
      if (bank_act_wait[7*b +: 7] > act_most) act_most = bank_act_wait[7*b +: 7];
    end
  end
  assign shut      = (want || close || closing_q) && bank_open != 8'd0;
  assign pre_all   = shut && pre_most <= 6'd3;
  assign pre_found = pre_all || one_found && !shut;
  assign pre_first = pre_all ? pre_most[1:0] : one_first;
  assign pre_free  = (4'hf << pre_first) & ~(col ? 4'h1 << col_phase : 4'h0) & ~(act ? 4'h1 << act_phase : 4'h0);
  assign pre_phase = pre_free[0] ? 2'd0 : pre_free[1] ? 2'd1 : pre_free[2] ? 2'd2 : 2'd3;
  assign pre_bank  = one_bank;
  assign pre       = pre_found && !pre_all && pre_free != 4'h0;

  assign rested        = bank_open == 8'd0 && act_most == 7'd0 && refresh_wait == 10'd0;
  assign refresh       = (want || closing_q) && bank_open == 8'd0 && act_most <= 7'd3 && refresh_wait <= 10'd3;
  assign refresh_phase = act_most[1:0] > refresh_wait[1:0] ? act_most[1:0] : refresh_wait[1:0];

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      write_q   <= 1'b0;
      closing_q <= 1'b0;
    end else begin
      if (col) write_q <= col_write;
      closing_q <= run && (closing_q ? !refresh : pre_all && want);
    end
  end

  // Properties -------------------------------------------------------------------------------------

  // The banks as the commands leave them: open or closed, the row, and whether a READ or WRITE has come since the
  // ACTIVATE. mc_bank has to say the same.
  logic [7:0]   m_open_q, m_used_q;
  logic [127:0] m_row_q;

  always_ff @(posedge clk) begin
    if (!rst_n || !run) begin
      m_open_q <= 8'd0;
      m_used_q <= 8'd0;
      m_row_q  <= 128'd0;
    end else begin
      if (pre_all) m_open_q <= 8'd0;
      if (pre) m_open_q[pre_bank] <= 1'b0;
      if (col) m_used_q[col_bank] <= 1'b1;
      if (act) begin
        m_open_q[act_bank]          <= 1'b1;
        m_used_q[act_bank]          <= 1'b0;
        m_row_q[16*act_bank +: 16]  <= act_row;
      end
    end
  end

  // One request is watched, as in mc_queue: how many older ones are left, and how many younger ones went first
  logic              watch_q, older, itself;
  logic              pick_q = 1'b0;   // chooses the request, as in mc_queue
  logic [QDEPTH-1:0] place_q;
  logic [8:0]        went_q;
  logic [7:0]        max_q;
  logic              run_q;

  assign itself = |(pop & place_q);
  assign older  = |(pop & (place_q - 1'b1));
  always_ff @(posedge clk) pick_q <= !pick_q;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      watch_q <= 1'b0;
      place_q <= '0;
      went_q  <= 9'd0;
    end else if (!watch_q || itself) begin
      watch_q <= req && req_ready && pick_q;
      place_q <= |pop ? (valid + 1'b1) >> 1 : valid + 1'b1;
      went_q  <= 9'd0;
    end else if (older) begin
      place_q <= place_q >> 1;
    end else if (|pop) begin
      went_q <= went_q + 9'd1;
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      run_q <= 1'b0;
      max_q <= 8'd0;
    end else begin
      run_q <= run;
      max_q <= max_pass;
    end
  end

  // What the bank and the limits say about each command. A property may not select with a signal as the index.
  logic [6:0] act_bank_now, act_wait_now;
  logic [4:0] col_bank_now;
  logic [5:0] col_wait_now, pre_bank_now;
  logic       act_open, col_open, pre_open, pre_used, no_wait;
  assign act_open     = m_open_q[act_bank];
  assign col_open     = m_open_q[col_bank];
  assign pre_open     = m_open_q[pre_bank];
  assign pre_used     = m_used_q[pre_bank];
  assign act_bank_now = bank_act_wait[7*act_bank +: 7];
  assign col_bank_now = bank_col_wait[5*col_bank +: 5];
  assign pre_bank_now = bank_pre_wait[6*pre_bank +: 6];
  assign act_wait_now = 7'(act_bank[2] ? act_wait1 : act_wait0);
  assign col_wait_now = col_write ? 6'(col_bank[2] ? wr_wait1 : wr_wait0) : col_bank[2] ? rd_wait1 : rd_wait0;
  assign no_wait      = {bank_act_wait, bank_col_wait, bank_pre_wait, act_wait0, act_wait1, rd_wait0, rd_wait1, wr_wait0, wr_wait1, refresh_wait} == '0;

  // The request that leaves the queue, and the oldest one of the bank of an ACTIVATE
  logic [26+SLOT_W:0] popped;
  logic               act_right;
  logic [15:0]        col_row_now;
  assign col_row_now = m_row_q[16*col_bank +: 16];
  always_comb begin
    popped    = '0;
    act_right = 1'b0;
    for (int i = 0; i < QDEPTH; i++) begin
      if (pop[i]) popped = popped | {write[i], bank[3*i +: 3], row[16*i +: 16], column[7*i +: 7], slot[SLOT_W*i +: SLOT_W]};
      if (first[i] && bank[3*i +: 3] == act_bank && row[16*i +: 16] == act_row) act_right = 1'b1;
    end
  end

  // What holds in every cycle after a reset, as in mc_queue: the watched request stands at its place and has been passed
  // as often as the queue says; nobody has been passed too often; and when an open bank has not had its READ or WRITE,
  // the oldest request of this bank asks for the open row. While the banks are closed for a REFRESH, none is open.
  logic watch_right, never_too_often, not_in_vain, sound;
  logic started_q = 1'b0;
  logic from_reset_q = 1'b0;

  always_comb begin
    watch_right     = !watch_q || (place_q & (place_q - 1'b1)) == '0 && (valid & place_q) != '0;
    never_too_often = 1'b1;
    not_in_vain     = 1'b1;
    for (int i = 0; i < QDEPTH; i++) begin
      if (watch_q && place_q[i] && 9'(passed[8*i +: 8]) != went_q) watch_right = 1'b0;
      if (valid[i] && passed[8*i +: 8] > max_pass) never_too_often = 1'b0;
    end
    for (int b = 0; b < 8; b++) begin
      logic served;
      served = !m_open_q[b] || m_used_q[b];
      for (int i = 0; i < QDEPTH; i++) if (first[i] && hit[i] && bank[3*i +: 3] == 3'(b)) served = 1'b1;
      if (!served) not_in_vain = 1'b0;
    end
  end
  assign sound = watch_right && never_too_often && not_in_vain && (!closing_q || m_open_q == 8'd0);

  always_ff @(posedge clk) started_q <= 1'b1;
  always_ff @(posedge clk) if (!rst_n) from_reset_q <= 1'b1;
  am_first: assume property (@(posedge clk) !started_q |-> !rst_n || sound);
  ap_sound: assert property (@(posedge clk) rst_n && started_q |-> sound);

  // The contract with the blocks around
  am_run: assume property (@(posedge clk) rst_n && (req || waiting || want || close) |-> run);
  am_open: assume property (@(posedge clk) rst_n |-> bank_open == m_open_q);
  am_row: assume property (@(posedge clk) rst_n |-> bank_row == m_row_q);
  am_urgent: assume property (@(posedge clk) rst_n && urgent |-> want);
  am_want: assume property (@(posedge clk) rst_n && want && !urgent |-> !waiting);
  am_close: assume property (@(posedge clk) rst_n && close |-> !waiting && !req);
  am_kept: assume property (@(posedge clk) rst_n && run && run_q |-> max_pass == max_q);

  // The limit on passes. The pins do not show it between a READ and a WRITE.
  ap_max_pass: assert property (@(posedge clk) rst_n && watch_q |-> went_q <= 9'(max_pass));

  // Each command suits the state of its bank and comes in a phase that every wait allows
  ap_act: assert property (@(posedge clk) rst_n && act |-> !act_open && act_bank_now <= 7'(act_phase) && act_wait_now <= 7'(act_phase) && refresh_wait <= 10'(act_phase));
  ap_col: assert property (@(posedge clk) rst_n && col |-> col_open && col_bank_now <= 5'(col_phase) && col_wait_now <= 6'(col_phase));
  ap_pre: assert property (@(posedge clk) rst_n && pre |-> pre_open && pre_bank_now <= 6'(pre_phase));
  ap_pre_all: assert property (@(posedge clk) rst_n && pre_all |-> m_open_q != 8'd0 && !act && !col && !pre && pre_most <= 6'(pre_phase));
  ap_refresh: assert property (@(posedge clk) rst_n && refresh |-> m_open_q == 8'd0 && !act && !col && !pre && act_most <= 7'(refresh_phase)
                               && refresh_wait <= 10'(refresh_phase));
  ap_phases: assert property (@(posedge clk) rst_n |-> !(col && act && col_phase == act_phase) && !(col && pre && col_phase == pre_phase) && !(act && pre && act_phase == pre_phase));

  ap_used: assert property (@(posedge clk) rst_n && pre |-> pre_used);
  // A row is closed for a request, for a REFRESH that is due (ap_due of mc_refresh), or at the end of the work
  ap_why: assert property (@(posedge clk) rst_n |-> (!pre || waiting) && (!pre_all || want || close));
  ap_stop: assert property (@(posedge clk) rst_n && (urgent || closing_q) |-> !act && !col && !pre);

  // The READ or WRITE is the one of the request that leaves the queue, and the ACTIVATE opens the row that the oldest
  // request of the bank needs
  ap_request: assert property (@(posedge clk) rst_n |-> col == |pop && (!col || popped == {col_write, col_bank, col_row_now, col_col, col_slot}));
  ap_act_row: assert property (@(posedge clk) rst_n && act |-> act_right);

  // There is always a way on: when no limit is under way, a request or a REFRESH that waits gets a command. And the oldest
  // request comes nearer to its end: it gets a command, or it is passed, which ap_max_pass allows only so many times.
  ap_way_on: assert property (@(posedge clk) rst_n && no_wait && (waiting || want) |-> act || col || pre || pre_all || refresh);
  ap_oldest_on: assert property (@(posedge clk) rst_n && no_wait && waiting && !stop |-> col || act && act_bank == bank[2:0] || pre && pre_bank == bank[2:0]);

  cp_passed: cover property (@(posedge clk) rst_n && from_reset_q && watch_q && went_q != 9'd0 && went_q <= 9'd7 && went_q == 9'(max_pass) && itself);
  cp_three: cover property (@(posedge clk) rst_n && from_reset_q && act && col && pre);
  cp_turn: cover property (@(posedge clk) rst_n && from_reset_q && col && !col_write && write_q);
  cp_shut: cover property (@(posedge clk) rst_n && from_reset_q && refresh && waiting);
endmodule
