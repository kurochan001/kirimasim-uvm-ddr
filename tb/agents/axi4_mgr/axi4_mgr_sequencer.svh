// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
class axi4_mgr_sequencer extends uvm_sequencer #(axi4_mgr_item);
  axi4_mgr_cfg cfg;       // for sequences that depend on the settings

  `uvm_component_utils(axi4_mgr_sequencer)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass
