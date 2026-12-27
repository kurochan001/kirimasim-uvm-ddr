// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The commands of software (section 5.2 of the specification). A write to SW_CMD sends one command in phase 0 of the
// second cycle after its edge, and busy stays 1 for wait_cycles cycles after that one.

module mc_init (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        start,        // a write to SW_CMD takes effect at the end of this cycle
  input  logic [1:0]  start_op,
  input  logic [2:0]  start_bank,   // bank group and bank address
  input  logic [13:0] start_a,
  input  logic [11:0] wait_cycles,
  output logic        send,         // the command goes to mc_dfi
  output logic [1:0]  op,
  output logic [2:0]  bank,
  output logic [13:0] a,
  output logic        busy
);

  logic        send_q;
  logic [1:0]  op_q;
  logic [2:0]  bank_q;
  logic [13:0] a_q;
  logic [12:0] left_q;

  assign send = send_q;
  assign op   = op_q;
  assign bank = bank_q;
  assign a    = a_q;
  assign busy = left_q != 13'd0;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      send_q <= 1'b0;
      op_q   <= 2'd0;
      bank_q <= 3'd0;
      a_q    <= 14'd0;
      left_q <= 13'd0;
    end else begin
      send_q <= start;
      if (start) begin
        op_q   <= start_op;
        bank_q <= start_bank;
        a_q    <= start_a;
        left_q <= 13'(wait_cycles) + 13'd2;  // the cycle of send, the one at the PHY interface, and the wait
      end else if (busy) begin
        left_q <= left_q - 13'd1;
      end
    end
  end

  am_start: assume property (@(posedge clk) rst_n && start |-> !busy);
endmodule
