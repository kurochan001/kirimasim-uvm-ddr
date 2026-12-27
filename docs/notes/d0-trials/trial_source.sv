// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// A stand-in for the controller, for the trials of step D0 alone. It is no design and no model for one: it
// starts the DRAM, sends bursts of random runs as early as the limits allow, refreshes, and compares each
// read with what it wrote. It fills four command slots in each cycle of clk.
module trial_source import trial_pkg::*; #(
    parameter int CL = 11, CWL = 9, TRCD = 11, TRP = 11, TRAS = 28, TRRD_S = 5, TRRD_L = 6, TFAW = 28, TCCD_L = 5,
    parameter int TWTR_S = 2, TWTR_L = 6, TWR = 12, TRTP = 6, TRTW = 8, TRFC = 280, TREFI = 6240,
    parameter int BURSTS = 2000,
    parameter bit LATE = 0,                       // a planted bug: the write data come one slot late
    parameter logic [3:0] CL_CODE = 4'b0010, parameter logic [2:0] CWL_CODE = 3'b000, TCCD_CODE = 3'b001
) (
    input  logic         clk,
    output slot_t        slot [4],
    output logic         reset_n, cke,
    output logic [3:0]   wr_en, rd_en,            // the slots that carry data
    output logic [127:0] wr_data,                 // 32 bits for each slot, the first half of a slot in the low bits
    output logic [15:0]  wr_mask,                 // 1 leaves a byte as it is
    input  logic         rd_valid,                // one whole burst
    input  logic [127:0] rd_data,
    output logic         done
);
  localparam int LONG_AGO = -100000, WINDOW = 8;
  // MR0 A[11:9] selects both WR and RTP. Only the two profiles of section 5.3 are used here.
  localparam logic [2:0] WR_RTP_CODE = TWR == 12 && TRTP == 6 ? 3'b001 :
                                       TWR == 18 && TRTP == 9 ? 3'b100 : 3'bxxx;
  typedef struct packed {logic we; logic [2:0] bank; logic [15:0] row; logic [6:0] col; logic [127:0] data; logic [15:0] mask;} burst_t;
  typedef logic [127:0][127:0] line_t;            // the bursts of a page

  burst_t waiting [$];
  line_t  written [bit [18:0]];                   // what was written, in pages, for the comparison
  logic [127:0] wanted [$];
  int     s = 0;                                  // the number of the slot
  bit     open [8];
  logic [15:0] row [8];
  int     t_act [8], t_pre [8], t_rd [8], t_wr [8];
  int     act_any, act_group [2], act_last [4], col_any, col_group [2], wr_any, wr_group [2], rd_any, t_ref, ref_due;
  bit     data_en [64], read_en [64];             // by slot, modulo 64
  logic [31:0] data_at [64];
  logic [3:0]  mask_at [64];
  int     made = 0, reads = 0, writes = 0, checks = 0, known = 0, refreshes = 0;
  bit     ready = 0;
  logic [9:0] at = '0;                            // the next address of the run, in bursts: 4 rows, 4 banks, 32 columns, 2 groups
  bit     run_we = 1;

  function automatic void make_one();
    automatic burst_t b;
    if ($urandom_range(7) == 0) at = 10'($urandom);   // a new run. Few addresses, so that most reads find written data
    if ($urandom_range(7) == 0) run_we = !run_we;
    // The bank group changes with every burst, so that a run can use every slot
    b = '{we: run_we, bank: {at[0], at[7:6]}, row: {14'd0, at[9:8]}, col: {2'd0, at[5:1]}, data: '0, mask: '0};
    if (b.we) begin
      for (int k = 0; k < 4; k++) b.data[32*k +: 32] = $urandom;
      if ($urandom_range(3) == 0) b.mask = 16'($urandom);
    end
    waiting.push_back(b);
    at++;
    made++;
  endfunction

  function automatic void did_activate(int k);
    open[k] = 1; t_act[k] = s; act_any = s; act_group[k / 4] = s;
    for (int i = 3; i > 0; i--) act_last[i] = act_last[i - 1];
    act_last[0] = s;
  endfunction

  function automatic bit may_activate(int k);
    return !open[k] && s >= t_pre[k] + TRP && s >= t_ref + TRFC && s >= act_any + TRRD_S && s >= act_group[k / 4] + TRRD_L && s >= act_last[3] + TFAW;
  endfunction

  function automatic bit may_precharge(int k);
    return s >= t_act[k] + TRAS && s >= t_rd[k] + TRTP && s >= t_wr[k] + CWL + 4 + TWR;
  endfunction

  function automatic bit may_access(int k, bit we);
    if (s < t_act[k] + TRCD || s < col_any + 4 || s < col_group[k / 4] + TCCD_L) return 0;
    if (we) return s >= rd_any + TRTW;
    return s >= wr_any + CWL + 4 + TWTR_S && s >= wr_group[k / 4] + CWL + 4 + TWTR_L;
  endfunction

  function automatic slot_t access(burst_t b);
    automatic int k = int'(b.bank);
    automatic bit [18:0] page = {b.bank, b.row};
    col_any = s; col_group[k / 4] = s;
    if (b.we) begin
      wr_any = s; wr_group[k / 4] = s; t_wr[k] = s; writes++;
      for (int i = 0; i < 4; i++) begin
        data_en[(s + CWL + LATE + i) % 64] = 1;
        data_at[(s + CWL + LATE + i) % 64] = b.data[32*i +: 32];
        mask_at[(s + CWL + LATE + i) % 64] = b.mask[4*i +: 4];
      end
      for (int i = 0; i < 16; i++) if (!b.mask[i]) written[page][b.col][8*i +: 8] = b.data[8*i +: 8];
    end else begin
      rd_any = s; t_rd[k] = s; reads++;
      for (int i = 0; i < 4; i++) read_en[(s + CL + i) % 64] = 1;
      if (written.exists(page)) wanted.push_back(written[page][b.col]);
      else wanted.push_back(128'bx);
    end
    return command(b.we ? WR : RD, b.bank, {1'b0, 1'b1, 2'b00, b.col, 3'b000});
  endfunction

  // The command of slot s: the oldest burst if it may go, or else a step for a burst behind it
  function automatic slot_t choose();
    automatic bit [7:0] taken = '0;
    if (s >= ref_due) begin                       // close every bank, then refresh
      automatic bit any = 0, may = 1;
      foreach (open[k]) begin any |= open[k]; if (open[k] && !may_precharge(k)) may = 0; end
      if (any) begin
        if (!may) return DESELECT;
        foreach (open[k]) begin if (open[k]) t_pre[k] = s; open[k] = 0; end
        return command(PRE, 3'd0, 14'h0400);
      end
      foreach (t_pre[k]) if (s < t_pre[k] + TRP) may = 0;
      if (!may || s < t_ref + TRFC) return DESELECT;
      t_ref = s; ref_due += TREFI; refreshes++;
      return command(REF, 3'd0, 14'd0);
    end
    foreach (waiting[i]) begin
      automatic int k = int'(waiting[i].bank);
      if (taken[k]) continue;                     // an older burst needs this bank
      taken[k] = 1;
      if (open[k] && row[k] == waiting[i].row) begin
        if (i == 0 && may_access(k, waiting[0].we)) return access(waiting.pop_front());
      end else if (open[k]) begin
        if (may_precharge(k)) begin open[k] = 0; t_pre[k] = s; return command(PRE, 3'(k), 14'd0); end
      end else if (may_activate(k)) begin
        row[k] = waiting[i].row;
        did_activate(k);
        return activate(3'(k), row[k]);
      end
    end
    return DESELECT;
  endfunction

  task automatic send(slot_t what, int after);    // during the start: one command, then a pause in slots
    slot[0] <= what;
    @(posedge clk) slot[0] <= DESELECT;
    repeat ((after + 3) / 4) @(posedge clk);
  endtask

  initial begin
    foreach (slot[p]) slot[p] = DESELECT;
    {reset_n, cke, wr_en, rd_en, wr_data, wr_mask, done} = '0;
    foreach (t_act[k]) begin t_act[k] = LONG_AGO; t_pre[k] = LONG_AGO; t_rd[k] = LONG_AGO; t_wr[k] = LONG_AGO; end
    foreach (act_group[g]) begin act_group[g] = LONG_AGO; col_group[g] = LONG_AGO; wr_group[g] = LONG_AGO; end
    foreach (act_last[i]) act_last[i] = LONG_AGO;
    act_any = LONG_AGO; col_any = LONG_AGO; wr_any = LONG_AGO; rd_any = LONG_AGO; t_ref = LONG_AGO;
    // The start of the device, with a short wait in place of the 200 and 500 microseconds
    repeat (50) @(posedge clk);
    reset_n <= 1;
    repeat (50) @(posedge clk);
    cke <= 1;
    repeat ((TRFC + 16) / 4) @(posedge clk);
    send(command(MRS, 3'd3, 14'd0), 8);
    send(command(MRS, 3'd6, {1'b0, TCCD_CODE, 10'd0}), 8);
    send(command(MRS, 3'd5, 14'h0400), 8);        // data mask on
    send(command(MRS, 3'd4, 14'd0), 8);
    send(command(MRS, 3'd2, {8'd0, CWL_CODE, 3'd0}), 8);
    send(command(MRS, 3'd1, 14'h0001), 8);        // the delay-locked loop on
    send(command(MRS, 3'd0, {2'd0, WR_RTP_CODE, 1'b1, 1'b0, CL_CODE[3:1], 1'b0, CL_CODE[0], 2'b00}), 24);
    send(command(ZQC, 3'd0, 14'h0400), 1024);
    ref_due = s + TREFI;
    ready = 1;
  end

  always @(posedge clk) begin
    for (int p = 0; p < 4; p++) begin
      if (ready) begin
        if (waiting.size() < WINDOW && made < BURSTS) make_one();
        slot[p] <= choose();
      end
      wr_en[p] <= data_en[s % 64];
      rd_en[p] <= read_en[s % 64];
      wr_data[32*p +: 32] <= data_at[s % 64];
      wr_mask[4*p +: 4] <= mask_at[s % 64];
      data_en[s % 64] = 0;
      read_en[s % 64] = 0;
      s++;
    end
    if (rd_valid) begin
      if (wanted.size() == 0) $error("read data that nobody asked for");
      else begin
        if (rd_data !== wanted[0]) $error("read %h, wanted %h", rd_data, wanted[0]);
        for (int i = 0; i < 16; i++) known += !$isunknown(wanted[0][8*i +: 8]);
        void'(wanted.pop_front());
        checks++;
      end
    end
    // s points past the four slots just prepared. The PHY latches them on the next clk
    // and needs one more cycle to send them, including the last falling edge of DQS.
    if (ready && made == BURSTS && waiting.size() == 0 && wanted.size() == 0 &&
        (writes == 0 || s >= wr_any + CWL + int'(LATE) + 4 + 2 * 4)) done <= 1;
  end
endmodule
