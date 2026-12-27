// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The AXI4 port (sections 2.3, 5.5 and 6.2 of the specification): bursts, requests, data and responses.
//
// Each direction has room for 8 bursts and 16 lines. A burst becomes one request for each line. The requests of the
// two directions go to the queue one after the other, and this is the order of section 5.5:
//
// - A read request goes when the buffer has a place for its line. So the block never sends a READ without room.
// - A write request goes when the data of its line is complete. The response of the burst follows its last request,
//   so a read whose address comes after the response stands behind the write.
//
// Reads with different IDs do not wait for each other. A read burst gives data when no older one with the same ID is
// left. The write responses come in the order of the addresses.

module mc_axi #(
  parameter int unsigned SLOT_W = 4   // the buffers have 2 to the power of SLOT_W lines each
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              enable,
  input  logic [1:0]        rows,         // MAP.ROWS, the size of the memory
  // AXI4
  input  logic [3:0]        arid,
  input  logic [31:0]       araddr,
  input  logic [7:0]        arlen,
  input  logic [2:0]        arsize,
  input  logic [1:0]        arburst,
  input  logic              arvalid,
  output logic              arready,
  output logic [3:0]        rid,
  output logic [63:0]       rdata,
  output logic [1:0]        rresp,
  output logic              rlast,
  output logic              rvalid,
  input  logic              rready,
  input  logic [3:0]        awid,
  input  logic [31:0]       awaddr,
  input  logic [7:0]        awlen,
  input  logic [2:0]        awsize,
  input  logic [1:0]        awburst,
  input  logic              awvalid,
  output logic              awready,
  input  logic [63:0]       wdata,
  input  logic [7:0]        wstrb,
  input  logic              wlast,
  input  logic              wvalid,
  output logic              wready,
  output logic [3:0]        bid,
  output logic [1:0]        bresp,
  output logic              bvalid,
  input  logic              bready,
  // Requests, one for each line
  output logic              req,
  output logic              req_write,
  output logic [29:4]       req_line,
  output logic [SLOT_W-1:0] req_slot,     // the place of the line in the buffer of its direction
  input  logic              req_ready,
  // The data of the DRAM
  input  logic              read_sent,    // a READ for the line in this place goes to the DRAM
  input  logic [SLOT_W-1:0] read_slot,
  input  logic              fill,         // the oldest READ gets its line
  input  logic [127:0]      fill_data,
  input  logic              fetch,        // the line in this place goes to the DRAM
  input  logic [SLOT_W-1:0] fetch_slot,
  output logic [127:0]      fetch_data,
  output logic [15:0]       fetch_strb,
  // Refused bursts, at their address handshakes
  output logic              rd_error,
  output logic [1:0]        rd_error_resp,
  output logic              wr_error,
  output logic [1:0]        wr_error_resp,
  output logic              outstanding   // a burst is outstanding
);

  localparam int unsigned LINES = 1 << SLOT_W;
  localparam int unsigned RUN = 8;        // requests of one direction in a row while the other direction waits
  localparam logic [1:0] OKAY = 2'd0, SLVERR = 2'd2, DECERR = 2'd3;

  // The address channels ---------------------------------------------------------------------------

  logic [3:0] rd_count_q, wr_count_q;     // outstanding bursts
  logic       ar, aw, w, r_done, b_done, rd_outside, wr_outside;

  assign outstanding   = rd_count_q != 4'd0 || wr_count_q != 4'd0;
  assign arready       = enable && rd_count_q < 4'd8;
  assign awready       = enable && wr_count_q < 4'd8;
  assign ar            = arvalid && arready;
  assign aw            = awvalid && awready;
  assign r_done        = rvalid && rready && rlast;
  assign b_done        = bvalid && bready;
  assign rd_outside    = rows == 2'd0 ? araddr[31:28] != 4'd0 : rows == 2'd1 ? araddr[31:29] != 3'd0 : araddr[31:30] != 2'd0;
  assign wr_outside    = rows == 2'd0 ? awaddr[31:28] != 4'd0 : rows == 2'd1 ? awaddr[31:29] != 3'd0 : awaddr[31:30] != 2'd0;
  assign rd_error_resp = rd_outside ? DECERR : arburst != 2'd1 || arsize != 3'd3 ? SLVERR : OKAY;
  assign wr_error_resp = wr_outside ? DECERR : awburst != 2'd1 || awsize != 3'd3 ? SLVERR : OKAY;
  assign rd_error      = ar && rd_error_resp != OKAY;
  assign wr_error      = aw && wr_error_resp != OKAY;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      rd_count_q <= 4'd0;
      wr_count_q <= 4'd0;
    end else begin
      rd_count_q <= rd_count_q + 4'(ar) - 4'(r_done);
      wr_count_q <= wr_count_q + 4'(aw) - 4'(b_done);
    end
  end

  // The read bursts --------------------------------------------------------------------------------

  // A burst has one of 8 places from its address to its last beat in the output register. The places are given out in
  // any order, so a FIFO keeps the order in which the bursts become requests.
  logic [7:0]        rb_busy_q, rb_refused, rb_free, rb_ready;
  logic [3:0]        rb_id_q    [8];
  logic [1:0]        rb_resp_q  [8];
  logic [8:0]        rb_beats_q [8];   // beats that are left
  logic              rb_high_q  [8];   // the next beat is the upper half of its line
  logic [7:0]        rb_after_q [8];   // older bursts with the same ID
  logic [SLOT_W-1:0] rb_slot_q  [8];   // the place of the next line
  logic [SLOT_W:0]   rb_held_q  [8];   // lines that have a place and are not given yet
  logic [2:0]        rb_new;

  // The burst that is being cut into requests
  logic              cut_q, cut_empty, cut_full, cut_next, cut_first_q;
  logic [2:0]        cut_burst, cut_out;
  logic [25:0]       cut_line_q, cut_line_out;
  logic [7:0]        cut_left_q, cut_left_out;
  logic [3:0]        cut_count;
  logic [2:0]        cut_burst_q;

  // The buffer. Its places are given out in turn.
  logic [127:0]      rd_data_q [LINES];
  logic [LINES-1:0]  rd_used_q, rd_full_q;
  logic [SLOT_W-1:0] rd_place_q, fill_slot;
  logic [SLOT_W:0]   sent_count;
  logic              sent_empty, sent_full, rd_go;

  // The output
  logic              give, give_found, give_last, give_free;
  logic [2:0]        give_burst, look_from_q;
  logic [127:0]      give_line;

  assign rb_free = ~rb_busy_q;
  always_comb begin
    rb_new = 3'd0;
    for (int n = 7; n >= 0; n--) if (rb_free[n]) rb_new = 3'(n);
  end

  // Lines of a burst: the beats and the half line before the first one, rounded up. A refused burst has no request.
  sync_fifo #(.WIDTH(37), .DEPTH(8)) u_cut (
    .clk, .rst_n, .clear(1'b0), .push(ar && !rd_error), .wdata({rb_new, araddr[29:4], 8'((10'(arlen) + 10'(araddr[3]) + 10'd2) >> 1)}),
    .pop(cut_next), .rdata({cut_out, cut_line_out, cut_left_out}), .count(cut_count), .empty(cut_empty), .full(cut_full)
  );
  assign cut_next = !cut_empty && (!cut_q || rd_go && cut_left_q == 8'd1);

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      cut_q       <= 1'b0;
      cut_first_q <= 1'b0;
      cut_burst_q <= 3'd0;
      cut_line_q  <= 26'd0;
      cut_left_q  <= 8'd0;
      rd_place_q  <= '0;
    end else begin
      if (cut_next) begin
        cut_q       <= 1'b1;
        cut_first_q <= 1'b1;
        cut_burst_q <= cut_out;
        cut_line_q  <= cut_line_out;
        cut_left_q  <= cut_left_out;
      end else if (rd_go) begin
        cut_q       <= cut_left_q != 8'd1;
        cut_first_q <= 1'b0;
        cut_line_q  <= cut_line_q + 26'd1;
        cut_left_q  <= cut_left_q - 8'd1;
      end
      if (rd_go) rd_place_q <= rd_place_q + 1'b1;
    end
  end
  assign cut_burst = cut_burst_q;

  sync_fifo #(.WIDTH(SLOT_W), .DEPTH(LINES)) u_sent (
    .clk, .rst_n, .clear(1'b0), .push(read_sent), .wdata(read_slot), .pop(fill), .rdata(fill_slot),
    .count(sent_count), .empty(sent_empty), .full(sent_full)
  );
  always_ff @(posedge clk) if (fill) rd_data_q[fill_slot] <= fill_data;

  // A burst may give a beat when it is the oldest one of its ID, and the beat is there
  for (genvar n = 0; n < 8; n++) begin : g_burst
    assign rb_refused[n] = rb_resp_q[n] != OKAY;
    assign rb_ready[n]   = rb_busy_q[n] && rb_after_q[n] == 8'd0 && (rb_refused[n] || rb_held_q[n] != '0 && rd_full_q[rb_slot_q[n]]);
  end

  // A burst that has begun goes on while it can. After its last beat the search begins one place further on. Its own place
  // can have a new burst by then, and that one waits for its turn. So a burst that is ready waits for at most one other
  // burst from each place.
  always_comb begin
    give_found = 1'b0;
    give_burst = look_from_q;
    for (int n = 7; n >= 0; n--) begin
      if (rb_ready[3'(32'(look_from_q) + n)]) begin
        give_found = 1'b1;
        give_burst = 3'(32'(look_from_q) + n);
      end
    end
  end
  assign give      = give_found && (!rvalid || rready);
  assign give_last = rb_beats_q[give_burst] == 9'd1;
  assign give_free = give && !rb_refused[give_burst] && (give_last || rb_high_q[give_burst]);
  assign give_line = rd_data_q[rb_slot_q[give_burst]];

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      rb_busy_q    <= 8'd0;
      rd_used_q    <= '0;
      rd_full_q    <= '0;
      look_from_q  <= 3'd0;
      rvalid       <= 1'b0;
      rid          <= 4'd0;
      rdata        <= 64'd0;
      rresp        <= OKAY;
      rlast        <= 1'b0;
      for (int n = 0; n < 8; n++) begin
        rb_id_q[n]    <= 4'd0;
        rb_resp_q[n]  <= OKAY;
        rb_beats_q[n] <= 9'd0;
        rb_high_q[n]  <= 1'b0;
        rb_after_q[n] <= 8'd0;
        rb_slot_q[n]  <= '0;
        rb_held_q[n]  <= '0;
      end
    end else begin
      for (int n = 0; n < 8; n++) begin
        if (ar && rb_new == 3'(n)) begin
          rb_busy_q[n]  <= 1'b1;
          rb_id_q[n]    <= arid;
          rb_resp_q[n]  <= rd_error_resp;
          rb_beats_q[n] <= 9'(arlen) + 9'd1;
          rb_high_q[n]  <= araddr[3];
          rb_held_q[n]  <= '0;
          for (int k = 0; k < 8; k++) rb_after_q[n][k] <= rb_busy_q[k] && rb_id_q[k] == arid && !(give && give_last && give_burst == 3'(k));
        end else begin
          if (give && give_last) rb_after_q[n][give_burst] <= 1'b0;
          if (give && give_burst == 3'(n)) begin
            rb_busy_q[n]  <= !give_last;
            rb_beats_q[n] <= rb_beats_q[n] - 9'd1;
            rb_high_q[n]  <= !rb_high_q[n];
          end
          if (give_free && give_burst == 3'(n)) rb_slot_q[n] <= rb_slot_q[n] + 1'b1;
          else if (rd_go && cut_first_q && cut_burst == 3'(n)) rb_slot_q[n] <= rd_place_q;
          rb_held_q[n] <= rb_held_q[n] + (SLOT_W+1)'(rd_go && cut_burst == 3'(n)) - (SLOT_W+1)'(give_free && give_burst == 3'(n));
        end
      end
      if (rd_go) rd_used_q[rd_place_q] <= 1'b1;
      if (fill) rd_full_q[fill_slot] <= 1'b1;
      if (give_free) begin
        rd_used_q[rb_slot_q[give_burst]] <= 1'b0;
        rd_full_q[rb_slot_q[give_burst]] <= 1'b0;
      end
      if (give) begin
        look_from_q  <= give_last ? give_burst + 3'd1 : give_burst;
        rvalid       <= 1'b1;
        rid          <= rb_id_q[give_burst];
        rresp        <= rb_resp_q[give_burst];
        rlast        <= give_last;
        rdata        <= rb_refused[give_burst] ? 64'd0 : rb_high_q[give_burst] ? give_line[127:64] : give_line[63:0];
      end else if (rready) begin
        rvalid       <= 1'b0;
      end
    end
  end

  // The write bursts -------------------------------------------------------------------------------

  // The bursts stand in the order of their addresses, in 8 places that are given out in turn: one pointer for the
  // address, one for the data, one for the response.
  logic [2:0]        wb_new_q, wb_data_q, wb_resp_place_q;
  logic [3:0]        wb_count_q;       // bursts whose data is not complete
  logic [7:0]        wb_done_q;        // the response may come
  logic [3:0]        wb_id_q    [8];
  logic [1:0]        wb_resp_q  [8];
  logic [25:0]       wb_line_q  [8];   // the line of the next beat
  logic [8:0]        wb_beats_q [8];   // beats that are left
  logic              wb_high_q  [8];

  // The buffer. A line collects its lower half first.
  logic [127:0]      wr_data_q [LINES];
  logic [15:0]       wr_strb_q [LINES];
  logic [25:0]       wr_line_q [LINES];
  logic [2:0]        wr_burst_q [LINES];
  logic [LINES-1:0]  wr_used_q, wr_last_q;
  logic [SLOT_W-1:0] wr_place_q, wr_next_q;   // of the line that collects data, and of the next request
  logic [SLOT_W:0]   wr_waiting_q;            // complete lines without a request
  logic [63:0]       low_data_q;
  logic [7:0]        low_strb_q;
  logic              w_refused, w_last, w_high, w_line, wr_go, b_load;

  assign w_refused  = wb_resp_q[wb_data_q] != OKAY;
  assign w_last     = wb_beats_q[wb_data_q] == 9'd1;
  assign w_high     = wb_high_q[wb_data_q];
  assign wready     = wb_count_q != 4'd0 && (w_refused || !wr_used_q[wr_place_q]);
  assign w          = wvalid && wready;
  assign w_line     = w && !w_refused && (w_high || w_last);
  assign fetch_data = wr_data_q[fetch_slot];
  assign fetch_strb = wr_strb_q[fetch_slot];
  assign b_load     = wb_done_q[wb_resp_place_q] && (!bvalid || bready);

  always_ff @(posedge clk) begin
    if (w_line) begin
      wr_data_q[wr_place_q]  <= w_high ? {wdata, low_data_q} : {64'd0, wdata};
      wr_strb_q[wr_place_q]  <= w_high ? {wstrb, low_strb_q} : {8'd0, wstrb};
      wr_line_q[wr_place_q]  <= wb_line_q[wb_data_q];
      wr_burst_q[wr_place_q] <= wb_data_q;
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      wb_new_q        <= 3'd0;
      wb_data_q       <= 3'd0;
      wb_resp_place_q <= 3'd0;
      wb_count_q      <= 4'd0;
      wb_done_q       <= 8'd0;
      wr_used_q       <= '0;
      wr_last_q       <= '0;
      wr_place_q      <= '0;
      wr_next_q       <= '0;
      wr_waiting_q    <= '0;
      low_data_q      <= 64'd0;
      low_strb_q      <= 8'd0;
      bvalid          <= 1'b0;
      bid             <= 4'd0;
      bresp           <= OKAY;
      for (int n = 0; n < 8; n++) begin
        wb_id_q[n]    <= 4'd0;
        wb_resp_q[n]  <= OKAY;
        wb_line_q[n]  <= 26'd0;
        wb_beats_q[n] <= 9'd0;
        wb_high_q[n]  <= 1'b0;
      end
    end else begin
      if (aw) begin
        wb_new_q             <= wb_new_q + 3'd1;
        wb_id_q[wb_new_q]    <= awid;
        wb_resp_q[wb_new_q]  <= wr_error_resp;
        wb_line_q[wb_new_q]  <= awaddr[29:4];
        wb_beats_q[wb_new_q] <= 9'(awlen) + 9'd1;
        wb_high_q[wb_new_q]  <= awaddr[3];
      end
      wb_count_q <= wb_count_q + 4'(aw) - 4'(w && w_last);
      if (w) begin
        wb_beats_q[wb_data_q] <= wb_beats_q[wb_data_q] - 9'd1;
        wb_high_q[wb_data_q]  <= !w_high;
        if (w_high) wb_line_q[wb_data_q] <= wb_line_q[wb_data_q] + 26'd1;
        if (w_last) wb_data_q <= wb_data_q + 3'd1;
        if (w_last && w_refused) wb_done_q[wb_data_q] <= 1'b1;
        low_data_q <= w_high || w_last ? 64'd0 : wdata;   // a line that begins with its upper half finds zeros here
        low_strb_q <= w_high || w_last ? 8'd0 : wstrb;
      end
      if (w_line) begin
        wr_used_q[wr_place_q] <= 1'b1;
        wr_last_q[wr_place_q] <= w_last;
        wr_place_q            <= wr_place_q + 1'b1;
      end
      wr_waiting_q <= wr_waiting_q + (SLOT_W+1)'(w_line) - (SLOT_W+1)'(wr_go);
      if (wr_go) begin
        wr_next_q <= wr_next_q + 1'b1;
        if (wr_last_q[wr_next_q]) wb_done_q[wr_burst_q[wr_next_q]] <= 1'b1;
      end
      if (fetch) wr_used_q[fetch_slot] <= 1'b0;
      if (b_load) begin
        bvalid                     <= 1'b1;
        bid                        <= wb_id_q[wb_resp_place_q];
        bresp                      <= wb_resp_q[wb_resp_place_q];
        wb_done_q[wb_resp_place_q] <= 1'b0;
        wb_resp_place_q            <= wb_resp_place_q + 3'd1;
      end else if (bready) begin
        bvalid                     <= 1'b0;
      end
    end
  end

  // The requests -----------------------------------------------------------------------------------

  // Up to RUN requests of one direction go in a row, so that the scheduler finds several of them together
  logic       rd_can, wr_can, turn;
  logic       dir_q;
  logic [3:0] run_q;

  assign rd_can    = cut_q && !rd_used_q[rd_place_q];
  assign wr_can    = wr_waiting_q != '0;
  assign turn      = dir_q ? rd_can && (!wr_can || run_q == 4'(RUN)) : wr_can && (!rd_can || run_q == 4'(RUN));
  assign req_write = dir_q ^ turn;
  assign req       = rd_can || wr_can;
  assign req_line  = req_write && wr_can ? wr_line_q[wr_next_q] : cut_line_q;   // a place without a line is not known
  assign req_slot  = req_write ? wr_next_q : rd_place_q;
  assign rd_go     = req && req_ready && !req_write;
  assign wr_go     = req && req_ready && req_write;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      dir_q <= 1'b0;
      run_q <= 4'd0;
    end else if (req && req_ready) begin
      dir_q <= req_write;
      run_q <= turn ? 4'd1 : run_q == 4'(RUN) ? run_q : run_q + 4'd1;
    end
  end

  // Properties -------------------------------------------------------------------------------------

  am_wlast: assume property (@(posedge clk) rst_n && w |-> wlast == w_last);
  am_fill: assume property (@(posedge clk) rst_n && fill |-> !sent_empty);

  ap_r_kept: assert property (@(posedge clk) rst_n && rvalid && !rready |=> !rst_n || rvalid && $stable({rid, rdata, rresp, rlast}));
  ap_b_kept: assert property (@(posedge clk) rst_n && bvalid && !bready |=> !rst_n || bvalid && $stable({bid, bresp}));
  ap_most: assert property (@(posedge clk) rst_n |-> rd_count_q <= 4'd8 && wr_count_q <= 4'd8);
  ap_place: assert property (@(posedge clk) rst_n && ar |-> rb_free != 8'd0);
  ap_fetch: assert property (@(posedge clk) rst_n && fetch |-> wr_used_q[fetch_slot]);
  ap_room: assert property (@(posedge clk) rst_n && read_sent |-> rd_used_q[read_slot] && !rd_full_q[read_slot]);
  ap_wready: assert property (@(posedge clk) rst_n && wready |-> wb_count_q != 4'd0);

  // The turn of the read bursts: while one is ready and waits, no other place ends a second burst.
  logic [7:0] ended_q [8];
  for (genvar n = 0; n < 8; n++) begin : g_turn
    always_ff @(posedge clk) begin
      if (!rst_n || !rb_ready[n] || give && give_burst == 3'(n)) ended_q[n] <= 8'd0;
      else if (give && give_last) ended_q[n] <= ended_q[n] | 8'd1 << give_burst;
    end
    ap_turn: assert property (@(posedge clk) rst_n && rb_ready[n] && give && give_last && give_burst != 3'(n) |-> !ended_q[n][give_burst]);
  end
endmodule
