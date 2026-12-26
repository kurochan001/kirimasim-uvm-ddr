// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Trial 3 of step D0: assertions with two clocks, CK for the command and DQS for the data that belong to it. The
// release 0.7.3 of kirimasim refuses them. tb_pins.sv uses this file when the macro TWO_CLOCKS is defined.
module trial_rules import trial_pkg::*; #(parameter int CWL = 9, CL = 11, TCK = 1250) (
    input logic        ck, cs_n, act_n,
    input logic [16:0] a,
    input wire         dqs_t
);
  timeunit 1ps; timeprecision 1ps;
  logic write, read, strobe;
  assign write = !cs_n && act_n && a[16:14] == WR, read = !cs_n && act_n && a[16:14] == RD;
  assign strobe = dqs_t;       // a clock that is one bit of a net with two drivers ends in an internal error (gap 1 of the record)

  // From a command to the first rising edge of its strobe. The edge may be a quarter of a clock late, and no more.
  // The latency is a parameter of the module, because an argument of a property in ## is refused (gap 2 of the record)
  property write_strobe;
    time due;
    @(posedge ck) write ##CWL (1'b1, due = $time) |-> @(posedge strobe) $time - due < TCK / 4;
  endproperty
  property read_strobe;
    time due;
    @(posedge ck) read ##CL (1'b1, due = $time) |-> @(posedge strobe) $time - due < TCK / 4;
  endproperty
  ap_write_strobe: assert property (write_strobe) else $error("ap_write_strobe: the strobe of a write is late");
  ap_read_strobe:  assert property (read_strobe) else $error("ap_read_strobe: the strobe of a read is late");
  cp_write_strobe: cover property (write_strobe);
  cp_read_strobe:  cover property (read_strobe);
endmodule
