// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The error log (section 6.3 of the specification): what ERR_INFO and ERR_ADDR hold.
//
// The bits VALID and OVERFLOW are in the register block, which clears them on a write of 1. A set wins over a clear
// in the same cycle there. This block says when to set them, and keeps the other fields.

module mc_errlog (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        rd_error,        // the address handshake of a refused read burst
  input  logic [1:0]  rd_resp,
  input  logic [3:0]  rd_id,
  input  logic [31:0] rd_addr,
  input  logic        wr_error,        // the same for a write burst
  input  logic [1:0]  wr_resp,
  input  logic [3:0]  wr_id,
  input  logic [31:0] wr_addr,
  input  logic        valid,           // ERR_INFO.VALID
  input  logic        valid_clear,     // a write of 1 to it takes effect
  input  logic        overflow,        // ERR_INFO.OVERFLOW
  input  logic        overflow_clear,
  output logic        valid_set,
  output logic        overflow_set,
  output logic        write,
  output logic [1:0]  resp,
  output logic [3:0]  id,
  output logic [31:0] addr
);

  logic        room;
  logic        write_q;
  logic [1:0]  resp_q;
  logic [3:0]  id_q;
  logic [31:0] addr_q;

  // A clear of this cycle makes room for an error of this cycle. The read burst comes first.
  assign room         = !valid || valid_clear;
  assign valid_set    = rd_error || wr_error;
  assign overflow_set = (rd_error || wr_error) && !room || rd_error && wr_error;
  assign write        = write_q;
  assign resp         = resp_q;
  assign id           = id_q;
  assign addr         = addr_q;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      write_q <= 1'b0;
      resp_q  <= 2'd0;
      id_q    <= 4'd0;
      addr_q  <= 32'd0;
    end else if (room && (rd_error || wr_error)) begin
      write_q <= !rd_error;
      resp_q  <= rd_error ? rd_resp : wr_resp;
      id_q    <= rd_error ? rd_id : wr_id;
      addr_q  <= rd_error ? rd_addr : wr_addr;
    end
  end

  // Properties -------------------------------------------------------------------------------------

  // A model that takes the events of a cycle one after the other: the clears, the read burst, the write burst
  logic        m_valid_q, m_overflow_q, valid1, valid2, valid3, overflow1, overflow2, overflow3;
  logic [38:0] m_entry_q, entry2, entry3;

  assign valid1    = m_valid_q && !valid_clear;
  assign overflow1 = m_overflow_q && !overflow_clear;
  assign valid2    = valid1 || rd_error;
  assign overflow2 = overflow1 || rd_error && valid1;
  assign entry2    = rd_error && !valid1 ? {1'b0, rd_resp, rd_id, rd_addr} : m_entry_q;
  assign valid3    = valid2 || wr_error;
  assign overflow3 = overflow2 || wr_error && valid2;
  assign entry3    = wr_error && !valid2 ? {1'b1, wr_resp, wr_id, wr_addr} : entry2;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      m_valid_q    <= 1'b0;
      m_overflow_q <= 1'b0;
      m_entry_q    <= 39'd0;
    end else begin
      m_valid_q    <= valid3;
      m_overflow_q <= overflow3;
      m_entry_q    <= entry3;
    end
  end

  // The two bits in the register block, as section 4.1 describes a W1C bit
  logic b_valid_q, b_overflow_q;
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      b_valid_q    <= 1'b0;
      b_overflow_q <= 1'b0;
    end else begin
      b_valid_q    <= valid_set || b_valid_q && !valid_clear;
      b_overflow_q <= overflow_set || b_overflow_q && !overflow_clear;
    end
  end
  am_valid: assume property (@(posedge clk) rst_n |-> valid == b_valid_q);
  am_overflow: assume property (@(posedge clk) rst_n |-> overflow == b_overflow_q);

  ap_valid: assert property (@(posedge clk) rst_n |-> valid == m_valid_q);
  ap_overflow: assert property (@(posedge clk) rst_n |-> overflow == m_overflow_q);
  ap_entry: assert property (@(posedge clk) rst_n |-> {write, resp, id, addr} == m_entry_q);

  // The first sample is in reset or in any state that fits, as in mc_bank
  logic started_q = 1'b0;
  logic from_reset_q = 1'b0;
  logic sound;
  assign sound = b_valid_q == m_valid_q && b_overflow_q == m_overflow_q && {write_q, resp_q, id_q, addr_q} == m_entry_q;
  always_ff @(posedge clk) started_q <= 1'b1;
  always_ff @(posedge clk) if (!rst_n) from_reset_q <= 1'b1;
  am_first: assume property (@(posedge clk) !started_q |-> !rst_n || sound);
  ap_sound: assert property (@(posedge clk) rst_n && started_q |-> sound);

  cp_both: cover property (@(posedge clk) rst_n && from_reset_q && rd_error && wr_error && valid && valid_clear);
  cp_kept: cover property (@(posedge clk) rst_n && from_reset_q && !valid && overflow && id != 4'd0);
endmodule
