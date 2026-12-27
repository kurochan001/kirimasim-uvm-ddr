// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// mc_errlog with random errors and clears, often in the same cycle. The bench holds the bits VALID and OVERFLOW as the
// register block does, and the log as section 6.3 describes it: the clear first, then the read burst, then the write burst.
module automatic tb;
  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  int checks = 0, together = 0, saved = 0;

  logic        rd_error = 1'b0, wr_error = 1'b0, valid = 1'b0, valid_clear = 1'b0, overflow = 1'b0, overflow_clear = 1'b0;
  logic [1:0]  rd_resp = '0, wr_resp = '0, resp;
  logic [3:0]  rd_id = '0, wr_id = '0, id;
  logic [31:0] rd_addr = '0, wr_addr = '0, addr;
  logic        valid_set, overflow_set, write;
  mc_errlog dut (.*);

  bit        m_valid = 1'b0, m_overflow = 1'b0;
  bit [38:0] m_log = '0;

  function automatic void error(bit [38:0] entry);
    if (m_valid) m_overflow = 1'b1;
    else m_log = entry;
    m_valid = 1'b1;
  endfunction

  initial begin
    repeat (2) @(posedge clk);
    #1 rst_n = 1'b1;
    for (int n = 0; n < 20000; n++) begin
      #1;
      checks++;
      if ({valid, overflow} !== {m_valid, m_overflow}) $error("BITS: VALID %b and OVERFLOW %b, expected %b and %b", valid, overflow, m_valid, m_overflow);
      if ({write, resp, id, addr} !== m_log) $error("LOG: %h, expected %h", {write, resp, id, addr}, m_log);
      {rd_error, wr_error, valid_clear, overflow_clear} = 4'($urandom & $urandom);
      {rd_resp, rd_id, rd_addr} = {2'($urandom_range(3, 2)), 4'($urandom), $urandom};
      {wr_resp, wr_id, wr_addr} = {2'($urandom_range(3, 2)), 4'($urandom), $urandom};
      together += 32'(rd_error && wr_error);
      saved += 32'(m_valid && valid_clear && (rd_error || wr_error));
      #1;
      if (valid_clear) m_valid = 1'b0;
      if (overflow_clear) m_overflow = 1'b0;
      if (rd_error) error({1'b0, rd_resp, rd_id, rd_addr});
      if (wr_error) error({1'b1, wr_resp, wr_id, wr_addr});
      @(posedge clk);
      // A set wins over a clear
      valid    <= valid_set || valid && !valid_clear;
      overflow <= overflow_set || overflow && !overflow_clear;
    end
    checks++;
    if (together == 0 || saved == 0) $error("COVER: %0d errors together, %0d saved by a clear", together, saved);
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
