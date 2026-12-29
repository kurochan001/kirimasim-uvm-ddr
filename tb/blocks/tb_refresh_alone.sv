// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// mc_refresh alone, for the items REF-03 and REF-05. The test plays the registers and the scheduler.
interface mc_refresh_if (input logic clk, input logic rst_n);
  logic        enable, work, waiting, rested, refresh;
  logic [12:0] trefi;
  logic [2:0]  postpone;
  logic        run, ending, want, urgent, close, late;
  logic [3:0]  debt;

  // The values of the cycle that the edge ends
  clocking cb @(posedge clk);
    default input #1step;
    input rst_n, enable, work, waiting, rested, refresh, trefi, postpone, run, ending, want, urgent, close, late, debt;
  endclocking

  function automatic void idle();
    enable <= 1'b0; work <= 1'b0; waiting <= 1'b0; rested <= 1'b1; refresh <= 1'b0; trefi <= 13'd64; postpone <= 3'd0;
  endfunction
endinterface

module tb_refresh_alone;
  import uvm_pkg::*;
  import mc_refresh_test_pkg::*;

  clk_rst_if    clk_rst ();
  mc_refresh_if refresh (.clk(clk_rst.clk), .rst_n(clk_rst.rst_n));

  mc_refresh u_dut (
    .clk(clk_rst.clk), .rst_n(clk_rst.rst_n), .enable(refresh.enable), .trefi(refresh.trefi), .postpone(refresh.postpone), .work(refresh.work),
    .waiting(refresh.waiting), .rested(refresh.rested), .refresh(refresh.refresh), .run(refresh.run), .ending(refresh.ending), .want(refresh.want),
    .urgent(refresh.urgent), .close(refresh.close), .debt(refresh.debt), .late(refresh.late));

  initial begin
    uvm_config_db#(virtual clk_rst_if)::set(null, "uvm_test_top", "clk_rst", clk_rst);
    uvm_config_db#(virtual mc_refresh_if)::set(null, "uvm_test_top", "vif", refresh);
    run_test();
  end
endmodule
