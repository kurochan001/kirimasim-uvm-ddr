// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Gives the ports of each cycle to every component that has subscribed, in one call for each cycle.
class ddr_mc_sampler extends uvm_component;
  virtual ddr_mc_probe_if vif;
  uvm_analysis_port #(ddr_mc_ports_t) ap;

  `uvm_component_utils(ddr_mc_sampler)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      @(vif.cb);
      ap.write(vif.cb.now);
    end
  endtask
endclass

// The settings of the environment. The test makes the object, fills in the interfaces and hands it over as "cfg".
class ddr_mc_env_cfg extends uvm_object;
  apb_cfg                 apb;
  axi4_mgr_cfg            axi;
  irq_cfg                 irq;
  virtual clk_rst_if      clk_rst;
  virtual ddr_mc_probe_if probe;

  `uvm_object_utils(ddr_mc_env_cfg)

  function new(string name = "ddr_mc_env_cfg");
    super.new(name);
    apb = apb_cfg::type_id::create("apb");
    axi = axi4_mgr_cfg::type_id::create("axi");
    irq = irq_cfg::type_id::create("irq");
  endfunction

  // The agents drive the ports, or only watch them. A bench that plays the block itself has no use for a driver.
  function void set_active(uvm_active_passive_enum value);
    apb.is_active = value;
    axi.is_active = value;
  endfunction
endclass

class ddr_mc_env extends uvm_env;
  ddr_mc_env_cfg      cfg;
  apb_agent           apb;
  axi4_mgr_agent      axi;
  irq_agent           irq;
  ddr_mc_sampler      sampler;
  ddr_mc_scoreboard   scoreboard;
  ddr_mc_perf_monitor perf;
  ddr_mc_coverage     coverage;
  ddr_mc_waits        waits;
  ddr_mc_sw           sw;                              // the C driver
  ddr_mc_reg_block    regs;
  apb_reg_adapter     adapter;
  uvm_reg_predictor #(apb_item) predictor;             // the model follows every access on the bus, whoever makes it

  `uvm_component_utils(ddr_mc_env)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(ddr_mc_env_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("CFG", "ddr_mc_env has no cfg")
    if (cfg.probe == null || cfg.clk_rst == null) `uvm_fatal("CFG", "the cfg of ddr_mc_env has not every interface")
    uvm_config_db#(apb_cfg)::set(this, "apb", "cfg", cfg.apb);
    uvm_config_db#(axi4_mgr_cfg)::set(this, "axi", "cfg", cfg.axi);
    uvm_config_db#(irq_cfg)::set(this, "irq", "cfg", cfg.irq);
    apb = apb_agent::type_id::create("apb", this);
    axi = axi4_mgr_agent::type_id::create("axi", this);
    irq = irq_agent::type_id::create("irq", this);
    sampler = ddr_mc_sampler::type_id::create("sampler", this);
    sampler.vif = cfg.probe;
    scoreboard = ddr_mc_scoreboard::type_id::create("scoreboard", this);
    perf = ddr_mc_perf_monitor::type_id::create("perf", this);
    coverage = ddr_mc_coverage::type_id::create("coverage", this);
    coverage.vif = cfg.probe;
    waits = ddr_mc_waits::type_id::create("waits", this);
    sw = ddr_mc_sw::type_id::create("sw", this);
    regs = ddr_mc_reg_block::type_id::create("regs");
    regs.build();
    regs.exclude_from_bit_bash();
    adapter = apb_reg_adapter::type_id::create("adapter");
    adapter.supports_byte_enable = 1'b0;               // the block takes whole words alone (section 4.1)
    predictor = uvm_reg_predictor#(apb_item)::type_id::create("predictor", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    sampler.ap.connect(scoreboard.analysis_export);
    sampler.ap.connect(perf.analysis_export);
    sampler.ap.connect(coverage.analysis_export);
    perf.scoreboard = scoreboard;
    sampler.ap.connect(waits.analysis_export);
    waits.scoreboard = scoreboard;
    predictor.map = regs.default_map;
    predictor.adapter = adapter;
    apb.ap.connect(predictor.bus_in);
    regs.default_map.set_auto_predict(0);
    if (cfg.apb.is_active == UVM_ACTIVE) begin
      regs.default_map.set_sequencer(apb.sequencer, adapter);
      sw.sequencer = apb.sequencer;
    end
    sw.vif = cfg.apb.vif;
  endfunction
endclass
