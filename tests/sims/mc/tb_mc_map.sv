// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// mc_map with random lines and lines that differ in one bit. The model builds the address from the place, and two
// lines never share a place.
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

  logic [1:0]  mode = 2'd0;
  logic [29:4] line = '0;
  logic        bg;
  logic [1:0]  ba;
  logic [15:0] row;
  logic [6:0]  col;
  mc_map dut (.*);

  initial begin
    @(posedge clk) #1 rst_n = 1'b1;
    for (int m = 0; m < 3; m++) begin
      int seen [bit [25:0]];
      #1 mode = 2'(m);
      for (int n = 0; n < 6000; n++) begin
        bit [31:0] address, back;
        if (n % 27 == 0) line = 26'($urandom); else line ^= 26'd1 << (n % 27 - 1);
        #1 address = {2'd0, line, 4'd0};
        // Section 5.4: the row is A[29:14] in every map
        back = '0;
        back[29:14] = row;
        case (m)
          0: begin back[13:12] = ba; back[11] = bg; back[10:4] = col; end
          1: begin back[13:12] = ba; back[11:5] = col; back[4] = bg; end
          default: begin back[13:12] = ba ^ address[15:14]; back[11:5] = col; back[4] = bg ^ address[16]; end
        endcase
        checks++;
        if (back != address) $error("MAP%0d: the address %h has the place bg %b ba %b row %h col %h", m, address, bg, ba, row, col);
        if (seen.exists({row, ba, bg, col}) && seen[{row, ba, bg, col}] != 32'(line)) $error("MAP%0d: two lines have one place", m);
        seen[{row, ba, bg, col}] = 32'(line);
        @(posedge clk);
      end
    end
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
