// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// AXI-11: how long each VALID of the manager waits for its READY, in every test. Section 2.3 promises a handshake after a finite time,
// and no run can show "never". So a wait of more than `limit` cycles, a number of this bench alone, is reported for somebody to look at.
//
// The promise holds while CTRL.ENABLE is 1 and TRFC / 4 + 40 is less than TREFI, so the other cycles do not count. A beat of write
// data whose address the block has not taken waits for the manager and not for the block. Cycles in which the manager holds back an answer count.
class ddr_mc_waits extends uvm_component;
  uvm_analysis_imp #(ddr_mc_ports_t, ddr_mc_waits) analysis_export;

  ddr_mc_scoreboard scoreboard;                        // for the values of the registers
  int limit = 4000;
  int longest[3];                                      // of ARVALID, AWVALID and WVALID

  protected int    waited[3], beats_owed;
  protected bit    told[3];
  protected string names[3] = '{"ARVALID", "AWVALID", "WVALID"};

  `uvm_component_utils(ddr_mc_waits)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    analysis_export = new("analysis_export", this);
  endfunction

  // The cycles that a VALID has waited by now, 0 for one that does not wait
  function int waits(int channel);
    return waited[channel];
  endfunction

  virtual function void write(ddr_mc_ports_t t);
    bit [2:0] valid = {t.wvalid === 1'b1, t.awvalid === 1'b1, t.arvalid === 1'b1}, ready = {t.wready === 1'b1, t.awready === 1'b1, t.arready === 1'b1};
    bit       promised = scoreboard.register_value(R_CTRL) == 1 &&
                         int'(scoreboard.register_value(R_TIM1) >> 16) / 4 + 40 < int'(scoreboard.register_value(R_REFRESH) & 32'h1fff);
    if (t.rst_n !== 1'b1) begin beats_owed = 0; foreach (waited[n]) begin waited[n] = 0; told[n] = 1'b0; end return; end
    foreach (waited[n]) begin
      if (!valid[n] || ready[n]) begin waited[n] = 0; told[n] = 1'b0; end
      else if (promised && (n != 2 || beats_owed > 0)) waited[n]++;
      if (waited[n] > longest[n]) longest[n] = waited[n];
      if (waited[n] > limit && !told[n]) begin
        told[n] = 1'b1;
        `uvm_error("WAIT_LONG", $sformatf("%s waits for more than %0d cycles. That is a limit of the bench: find out why, it does not say that the wait never ends", names[n], limit))
      end
    end
    if (valid[1] && ready[1]) beats_owed += int'(t.awlen) + 1;
    if (valid[2] && ready[2]) beats_owed--;
  endfunction

  virtual function void report_phase(uvm_phase phase);
    `uvm_info("WAITS", $sformatf("the longest waits of ARVALID, AWVALID and WVALID were %0d, %0d and %0d cycles", longest[0], longest[1], longest[2]), UVM_LOW)
  endfunction
endclass
