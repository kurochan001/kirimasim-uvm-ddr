// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// mc_refresh with random intervals, and three long ones around a power of two, a scheduler that answers late, and starts and ends at random times. The model
// counts the cycles since the start.
module automatic tb;
  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  int checks = 0;

  function automatic int between(int low, int high);
    return $urandom_range(high, low);
  endfunction
  function automatic bit chance(int percent);
    return between(0, 99) < percent;
  endfunction

  logic        enable = 1'b0, work = 1'b0, waiting = 1'b0, rested = 1'b1, refresh = 1'b0;
  logic [12:0] trefi = 13'd10;
  logic [2:0]  postpone = 3'd0;
  logic        run, ending, want, urgent, close, late;
  logic [3:0]  debt;
  mc_refresh dut (.*);

  bit m_run = 1'b0, m_ran = 1'b0;   // in this cycle, and in the one before
  int m_debt = 0, m_count = 0, lates = 0, ends = 0, ticks = 0, together = 0;

  initial begin
    int answer = 0, slow = 5, busy = 50, keep = 0, starts = 0;
    int long_ones [3] = '{4096, 4097, 8191};   // the counter has 13 bits, and TREFI goes up to 8191
    repeat (2) @(posedge clk);
    #1 rst_n = 1'b1;
    for (int n = 0; n < 80000; n++) begin
      bit tick, frozen;
      #1;
      refresh = 1'b0;
      if (!m_run && !m_ran && chance(30)) begin
        trefi = 13'(between(2, chance(50) ? 8 : 60)); postpone = 3'(between(0, 7)); slow = between(1, 3 * 32'(trefi)); busy = between(0, 90);
        keep = 0;
        if (starts < 3) begin trefi = 13'(long_ones[starts]); slow = 5; keep = 2 * long_ones[starts] + 10; end
        starts++;
        enable = 1'b1;
        m_run = 1'b1; m_debt = 0; m_count = 0;
      end else if (enable && keep > 0) keep--;
      else if (enable && chance(1)) enable = 1'b0;
      if (m_run && (enable || work)) waiting = chance(busy); else waiting = 1'b0;
      work = waiting || (enable || work) && m_run && chance(80);
      rested = chance(70);
      #1;
      // What the outputs say about this cycle
      frozen = !enable && !work;
      tick = m_run && !frozen && m_count == 32'(trefi) - 1;
      checks++;
      if (run !== m_run || 32'(debt) != m_debt) $error("DEBT: run %b and debt %0d, expected %b and %0d", run, debt, m_run, m_debt);
      if (urgent !== (m_debt > 32'(postpone)) || want !== (m_debt > 32'(postpone) || m_debt != 0 && !waiting)) $error("WANT: want %b and urgent %b with the debt %0d", want, urgent, m_debt);
      if (ending !== (m_run && !enable) || close !== (m_run && !enable && !work)) $error("CLOSE: ending %b, close %b", ending, close);
      // The scheduler sends the REFRESH some cycles after the wish
      if (want && answer == 0) answer = between(1, slow);
      else if (answer > 0) begin
        answer--;
        if (answer == 0 && m_debt != 0) refresh = 1'b1;
      end
      #1;
      checks++;
      if (late !== (tick && !refresh && m_debt == 8)) $error("LATE: %b with the debt %0d", late, m_debt);
      lates += 32'(late);
      ticks += 32'(tick);
      together += 32'(tick && refresh);
      @(posedge clk);
      m_ran = m_run;
      if (m_run) begin
        if (tick) m_count = 0; else if (!frozen) m_count++;
        if (frozen && rested && m_debt == 0) begin m_run = 1'b0; ends++; end
        else begin
          if (refresh && m_debt != 0) m_debt--;
          if (tick && m_debt < 9) m_debt++;
        end
      end
    end
    checks++;
    if (lates == 0 || ends < 10 || together == 0) $error("COVER: %0d late, %0d ends, %0d intervals, %0d with a REFRESH", lates, ends, ticks, together);
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
