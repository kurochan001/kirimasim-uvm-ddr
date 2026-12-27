// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Random bursts with random settings: the refresh, the passes, the maps and the stalls change with the seed. While they run,
// software reads STATUS, INT_STATUS and the counters and clears them, and it disables the block and enables it again.
class t_random extends ddr_mc_base_test;
  int unsigned bursts = 600;
  int unsigned refused_part = 4;                       // percent of the bursts, for each of three kinds
  bit          software = 1'b1;

  protected semaphore control;                         // who may disable the block and enable it again

  `uvm_component_utils(t_random)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.speed = $urandom_range(1) ? DDR4_2400 : DDR4_1600;
    settings.map_mode = $urandom_range(2);
    settings.map_rows = $urandom_range(2);
    settings.max_pass = $urandom_range(3) == 0 ? $urandom_range(2) : $urandom_range(40);
    settings.postpone = $urandom_range(7);
    settings.trefi = $urandom_range(1200, 200);
    cfg.axi.r_stall = $urandom_range(1) ? 0 : $urandom_range(60);
    cfg.axi.b_stall = $urandom_range(1) ? 0 : $urandom_range(60);
    cfg.apb.err_mode = APB_ERR_TO_SEQ;                 // a write of a setting can meet a busy block
  endfunction

  virtual task body();
    bit traffic_done = 1'b0;
    control = new(1);
    goals.need("a REFRESH came"); goals.need("a burst was refused");
    `uvm_info("SETTINGS", $sformatf("%0s map %0d rows %0d pass %0d postpone %0d trefi %0d stalls %0d %0d", settings.speed.name(), settings.map_mode, settings.map_rows, settings.max_pass,
      settings.postpone, settings.trefi, cfg.axi.r_stall, cfg.axi.b_stall), UVM_LOW)
    start_dram();
    fork
      begin
        for (int part = 0; part < 3; part++) begin
          ddr_mc_traffic_seq traffic = ddr_mc_traffic_seq::type_id::create("traffic");
          if (part > 0) next_map();
          traffic.count = bursts / 3;
          // Few lines, so that many bursts meet in one, or a whole page with bursts of up to 256 beats
          if ($urandom_range(3) == 0) begin traffic.patch_bytes = 4096; traffic.longs = 25; traffic.count = bursts / 9; end
          else begin traffic.patch_bytes = 64 << $urandom_range(3); traffic.longs = 0; end
          traffic.spread(settings.map_rows, $urandom_range(4, 1), $urandom_range(4, 1));
          traffic.reads = $urandom_range(80, 20);
          traffic.narrow = refused_part; traffic.fixed = refused_part; traffic.wrap = refused_part;
          if ($urandom_range(2) == 0) begin traffic.late_address = 0; traffic.late_data = 0; end
          run_axi(traffic);
          if ($urandom_range(1)) clk_rst.wait_cycles($urandom_range(600));
        end
        traffic_done = 1'b1;
      end
      if (software) while (!traffic_done) begin
        clk_rst.wait_cycles($urandom_range(400));
        something_of_software();
      end
    join
    wait_served();
    goals.hit("a REFRESH came", env.scoreboard.commands.exists(ddr_pkg::REFRESH));
    goals.hit("a burst was refused", refused_part == 0 || env.scoreboard.refused_bursts > 0);
  endtask

  // The three parts use the three maps. Each part writes its lines first, so the content of the part before does not matter
  protected task next_map();
    bit        refused;
    bit [31:0] value;
    control.get(1);
    disable_block();
    settings.map_mode = (settings.map_mode + 1) % 3;
    raw_access(1'b1, R_MAP, 32'(settings.map_rows << 4 | settings.map_mode), 4'hf, refused, value);
    if (refused) `uvm_error("MAP_REFUSED", "the block refused a new map while it is disabled")
    enable_block();
    control.put(1);
  endtask

  protected task something_of_software();
    bit        refused;
    bit [31:0] value;
    randcase
      6: raw_access(1'b0, 12'(4 * $urandom_range('h19)), 0, 4'hf, refused, value);
      3: raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value);
      2: raw_access(1'b1, R_INT_ENABLE, 32'($urandom_range(7)), 4'hf, refused, value);
      2: raw_access(1'b1, R_INT_STATUS, 32'($urandom_range(7)), 4'hf, refused, value);
      2: raw_access(1'b1, R_ERR_INFO, 32'($urandom_range(3)), 4'hf, refused, value);
      1: raw_access(1'b1, R_STAT_CLEAR, 32'h1, 4'hf, refused, value);
      1: raw_access(1'b1, R_SCHED, 32'($urandom_range(20)), 4'hf, refused, value);
      1: begin
        control.get(1);
        disable_block();
        if ($urandom_range(1)) raw_access(1'b1, R_SCHED, 32'($urandom_range(20)), 4'hf, refused, value);
        clk_rst.wait_cycles($urandom_range(200));
        if ($urandom_range(1)) begin
          int error;
          env.sw.refresh(settings.speed, $urandom_range(3, 1), error);
          if (error != 0) `uvm_error("SW_REFRESH", $sformatf("the C driver ended with the error %h", error))
        end
        enable_block();
        control.put(1);
      end
    endcase
  endtask
endclass

// RST-01: a reset of one clock edge in the middle of the traffic. The software starts the DRAM again, and new traffic follows.
class t_reset extends ddr_mc_base_test;
  `uvm_component_utils(t_reset)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    goals.need("a reset met open bursts");
    repeat (3) begin
      ddr_mc_traffic_seq traffic = ddr_mc_traffic_seq::type_id::create("traffic");
      start_dram();
      traffic.count = 200; traffic.spread(2, 2, 2);
      fork
        run_axi(traffic);
        clk_rst.wait_cycles($urandom_range(700, 100));
      join_any
      goals.hit("a reset met open bursts", env.axi.monitor.open_bursts() > 0);
      traffic.stop_here();
      reset_block(1);
      wait fork;
    end
    start_dram();
  endtask
endclass
