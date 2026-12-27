// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// What a manager has done, beside the coverage of the bursts and answers, which is that of the memory agent
class axi4_mgr_coverage extends uvm_component;
  uvm_analysis_imp #(axi4_mem_item, axi4_mgr_coverage) analysis_export;     // the bursts that have ended
  axi4_mem_monitor monitor;

  `uvm_component_utils(axi4_mgr_coverage)

  covergroup cg_manager with function sample(bit write, int size, int others, int lead);
    option.per_instance = 1;
    cp_write:  coverpoint write { bins read = {0}; bins write = {1}; }
    cp_size:   coverpoint size { bins bytes[] = {[0:3]}; }
    cp_others: coverpoint others { bins none = {0}; bins few = {[1:3]}; bins many = {[4:$]}; }     // open at the end of this one
    cp_lead:   coverpoint lead iff (write) { bins data_first = {[-100000:-1]}; bins together = {0}; bins address_first = {[1:100000]}; }
    x_others:  cross cp_write, cp_others;
  endgroup

  function new(string name, uvm_component parent);
    super.new(name, parent);
    analysis_export = new("analysis_export", this);
    cg_manager = new();
  endfunction

  virtual function void write(axi4_mem_item t);
    cg_manager.sample(t.write, int'(t.at.size), monitor.open_bursts(), int'(t.first_cycle) - int'(t.address_cycle));
  endfunction
endclass
