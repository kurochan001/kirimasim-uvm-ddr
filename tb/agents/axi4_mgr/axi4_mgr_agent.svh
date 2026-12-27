// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Needs a configuration named "cfg", with its virtual interface, from uvm_config_db. The bursts of the bus come from
// monitor.ap and monitor.request_ap, as items of the memory agent.
class axi4_mgr_agent extends uvm_agent;
  axi4_mgr_cfg       cfg;
  axi4_mem_cfg       monitor_cfg;
  axi4_mem_monitor   monitor;
  axi4_mgr_sequencer sequencer;     // these two only when active
  axi4_mgr_driver    driver;
  axi4_mem_coverage  coverage;      // these two only when coverage_on
  axi4_mgr_coverage  mgr_coverage;

  `uvm_component_utils(axi4_mgr_agent)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(axi4_mgr_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CFG", "axi4_mgr_agent has no cfg")
    if (cfg.vif == null) `uvm_fatal("CFG", "the cfg of axi4_mgr_agent has no virtual interface")
    is_active = cfg.is_active;
    cfg.vif.checks_on = cfg.checks_on;
    monitor_cfg = axi4_mem_cfg::type_id::create("monitor_cfg");
    monitor_cfg.vif = cfg.vif; monitor_cfg.is_active = UVM_PASSIVE; monitor_cfg.checks_on = cfg.checks_on;
    monitor = axi4_mem_monitor::type_id::create("monitor", this);
    monitor.cfg = monitor_cfg;
    if (cfg.coverage_on) begin
      coverage = axi4_mem_coverage::type_id::create("coverage", this);
      mgr_coverage = axi4_mgr_coverage::type_id::create("mgr_coverage", this);
      mgr_coverage.monitor = monitor;
    end
    if (is_active == UVM_ACTIVE) begin
      sequencer = axi4_mgr_sequencer::type_id::create("sequencer", this);
      driver = axi4_mgr_driver::type_id::create("driver", this);
      sequencer.cfg = cfg; driver.cfg = cfg;
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    if (coverage != null) begin monitor.ap.connect(coverage.analysis_export); monitor.ap.connect(mgr_coverage.analysis_export); end
    if (driver != null) driver.seq_item_port.connect(sequencer.seq_item_export);
  endfunction
endclass
