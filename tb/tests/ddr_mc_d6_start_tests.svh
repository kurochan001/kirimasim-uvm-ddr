// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The items of the priority 2 for the start of the DRAM (section 5.3) and for the depth of the queue (section 7.3).

// INIT-03: the C driver starts the DRAM with the 200 us and the 500 us in full. The checkers measure at the pins and at the PHY interface. This
// test measures the two long waits, the deadlines before the enable and the slots between the commands by itself.
class t_full_start_1600 extends ddr_mc_step_test;
  typedef struct { ddr_pkg::command_e kind; int register, cycle; } start_command_t;

  protected start_command_t started[$];                // the commands before the enable
  protected realtime        low_from = -1, reset_rose = -1, cke_rose = -1;
  protected int             cke_at = -1, cke_falls, quiet_at_rise;

  `uvm_component_utils(t_full_start_1600)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.power_up_ns = -1;                         // so the checkers want the full times too
  endfunction

  // RESET_n is 0 from the first edge of the reset on, which is before body()
  virtual task run_phase(uvm_phase phase);
    fork watch_cycles(); join_none
    super.run_phase(phase);
  endtask

  protected virtual function void look(ddr_mc_ports_t p);
    if (low_from < 0 && p.phy_reset_n === 1'b0) low_from = $realtime;
    if (reset_rose < 0 && p.phy_reset_n === 1'b1) reset_rose = $realtime;
    if (cke_rose < 0 && p.phy_cke === 1'b1) begin cke_rose = $realtime; cke_at = cycle; quiet_at_rise = int'(p.phy_cs_n === 4'hf); end
    if (cke_rose >= 0 && p.phy_cke !== 1'b1) cke_falls++;
    if (p.rst_n && enabled_at < 0 && p.phy_cs_n !== 4'hf) for (int phase = 0; phase < 4; phase++) if (p.phy_cs_n[phase] !== 1'b1) begin
      command_t       c = command_in(p, phase);
      start_command_t s;
      s.kind = c.kind; s.register = int'({c.group, c.bank}); s.cycle = cycle;
      started.push_back(s);
    end
  endfunction

  virtual task body();
    int             order[7] = '{3, 6, 5, 4, 2, 1, 0}, wrong = 0;
    limits_t        l = device_limits(settings.speed == DDR4_2400 ? 2400 : 1600);
    ddr_mc_mirror   mirror = new;
    ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes"), reads = ddr_mc_list_seq::type_id::create("reads");
    goals.need("RESET_n was 0 for 200 us and then CKE for 500 us"); goals.need("DES stood in each slot between the eight commands of the start");
    goals.need("CKE stayed at 1 through TDLLK from MR0 and TZQINIT from ZQCL"); goals.need("four lines were read back");
    longest_wait = 200_000;
    start_dram();
    `uvm_info("START", $sformatf("RESET_n was 0 for %0.3f us, and CKE for %0.3f us more. The first command came %0d cycles after CKE", (reset_rose - low_from) / 1us, (cke_rose - reset_rose) / 1us,
      started.size() > 0 ? started[0].cycle - cke_at : -1), UVM_LOW)
    if (reset_rose - low_from < 200us || cke_rose - reset_rose < 500us) `uvm_error("START_TIME", "a power-up time is too short")
    else goals.hit("RESET_n was 0 for 200 us and then CKE for 500 us", low_from >= 0);
    if (started.size() != 8) `uvm_error("START_COMMANDS", $sformatf("%0d commands before the enable, and not eight", started.size()))
    else begin
      foreach (order[n]) if (started[n].kind != ddr_pkg::MRS || started[n].register != order[n]) wrong++;
      if (started[7].kind != ddr_pkg::ZQCL) wrong++;
      if (4 * (started[0].cycle - cke_at) < l.txpr) wrong++;
      for (int n = 1; n < 8; n++) if (4 * (started[n].cycle - started[n-1].cycle) < (n == 7 ? l.tmod : l.tmrd)) wrong++;
      if (wrong != 0) `uvm_error("START_COMMANDS", $sformatf("%0d commands of the start have a wrong place", wrong))
      goals.hit("DES stood in each slot between the eight commands of the start", wrong == 0 && quiet_at_rise == 1);
      // CTRL.ENABLE is 1 from the cycle after the access on
      if (cke_falls != 0 || 4 * (enabled_at + 1 - started[6].cycle) < l.tdllk || 4 * (enabled_at + 1 - started[7].cycle) < l.tzqinit)
        `uvm_error("START_DEADLINE", $sformatf("the enable comes %0d cycles after MR0 and %0d after ZQCL, and CKE was 0 in %0d cycles", enabled_at + 1 - started[6].cycle, enabled_at + 1 - started[7].cycle, cke_falls))
      else goals.hit("CKE stayed at 1 through TDLLK from MR0 and TZQINIT from ZQCL");
    end
    for (int n = 0; n < 4; n++) begin
      addr_t at = addr_t'($urandom_range(32'h3fff_ffff)) & ~addr_t'(15);
      void'(writes.add(1'b1, n, at, 2)); void'(reads.add(1'b0, n, at, 2));
    end
    run_axi(writes); mirror.write_all(writes);
    run_axi(reads); mirror.compare_all(reads);
    goals.hit("four lines were read back", mirror.wrong == 0 && reads.items[3].completed());
  endtask
endclass

class t_full_start_2400 extends t_full_start_1600;
  `uvm_component_utils(t_full_start_2400)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.speed = DDR4_2400;
  endfunction
endclass

// PAR-01: bursts that need another row of one bank fill the queue, whatever its depth. The build gives the depth.
class t_full_queue extends ddr_mc_directed_test;
  protected ddr_mc_inner inner;

  `uvm_component_utils(t_full_queue)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(ddr_mc_inner)::get(this, "", "inner", inner)) `uvm_fatal("TEST", "the top gives no way to the queue")
  endfunction

  virtual task body();
    ddr_mc_traffic_seq stream = ddr_mc_traffic_seq::type_id::create("stream");
    goals.need("each place of the queue was taken at once");
    start_dram();
    for (int row = 0; row < 4; row++) stream.patches.push_back(32'h40_0000 + 32'h4000 * row);
    stream.count = 400; stream.longest = 8; stream.late_address = 0; stream.late_data = 0;
    run_axi(stream);
    wait_served();
    `uvm_info("QUEUE", $sformatf("%0d of %0d places were taken at once", inner.queue_most(), inner.queue_depth()), UVM_LOW)
    goals.hit("each place of the queue was taken at once", inner.queue_most() == inner.queue_depth());
  endtask
endclass

// INIT-04: the C driver with one mistake, which its platform makes. The simulation driver_mistakes gives the name in +MISTAKE and knows what has to
// be reported, so this test stands in no list of tests. The block keeps 3 cycles between two commands and sends no command in the
// cycle in which CKE rises. The mistakes that it cannot make by itself for this reason are in ddr_rules_start.
class ddr_mc_sw_wrong extends ddr_mc_sw;
  string               mistake;
  int                  made;
  int                  cut;                            // see wait_cycles
  protected int        waits;
  protected int        skip_looks;                     // reads of STATUS that the driver leaves out
  protected bit        stopped;
  protected bit [31:0] kept, sent[7];                  // writes to SW_CMD: the one held back, and the last one of each mode register
  protected int        repeated[3] = '{6, 2, 0};
  protected bit [13:0] mode_1 = 14'h0001;              // of section 5.3

  `uvm_component_utils(ddr_mc_sw_wrong)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task reg_read(bit [31:0] offset, output bit [31:0] value, output bit failed);
    if (offset == 32'(R_STATUS) && skip_looks > 0) begin skip_looks--; value = '0; failed = 1'b0; return; end
    super.reg_read(offset, value, failed);
  endtask

  // A command as the driver would send it, with its wait
  protected task send(bit [31:0] value, output bit failed);
    bit [31:0] status = 32'h1;
    super.reg_write(32'(R_SW_CMD), value, failed);
    while (status[0]) super.reg_read(32'(R_STATUS), status, failed);
  endtask

  virtual task reg_write(bit [31:0] offset, bit [31:0] value, output bit failed);
    bit       command = offset == 32'(R_SW_CMD), mrs = command && value[18:17] == 2'd0, zqcl = command && value[18:17] == 2'd3;
    bit [2:0] mr = value[16:14];
    failed = stopped;
    if (stopped) return;
    case (mistake)
      "without_mr5":   if (mrs && mr == 5) begin made++; return; end
      "without_zqcl":  if (zqcl) begin made++; super.wait_cycles(int'(value[31:20])); return; end      // the time for the DLL stays
      "swapped":
        if (mrs && mr == 2) begin kept = value; made++; value = value & ~32'h1_ffff | 32'h0000_4000 | 32'(mode_1); end
        else if (mrs && mr == 1) value = kept;
      "zqcl_short":    if (zqcl) begin made++; value[10] = 1'b0; end
      "wrong_cl":      if (mrs && mr == 0) begin made++; value[13:0] = 14'h0964; end                  // that of DDR4-2400
      "tmod":          if (mrs && mr == 0) begin made++; value[31:20] = '0; skip_looks = 1; end
      "enabled_early": if (zqcl) begin made++; value[31:20] = 12'd200; skip_looks = 1; end
      "cke_falls":
        if (mrs && mr == 2) begin made++; super.reg_write(32'(R_PINS), 32'h1, failed); stopped = 1'b1; failed = 1'b1; return; end
      "command_before_cke":
        if (offset == 32'(R_PINS) && value[1]) begin made++; super.reg_write(32'(R_SW_CMD), 32'h0010_c000, failed); super.reg_write(offset, value, failed); stopped = 1'b1; failed = 1'b1; return; end
      "again":         if (zqcl) begin made++; foreach (repeated[n]) send(sent[repeated[n]], failed); end
      "corrected":
        if (mrs && mr inside {0, 2, 6}) begin made++; sent[mr] = value; if (mr == 0) value[13:0] = 14'h0964; else value[3] = !value[3]; end
        else if (zqcl) foreach (repeated[n]) send(sent[repeated[n]], failed);
      default: ;
    endcase
    if (mrs && mistake != "corrected") sent[mr] = value;
    super.reg_write(offset, value, failed);
  endtask

  // The calls 1 to 3 are the waits with RESET_n at 0, with CKE at 0, and after CKE. The driver waits longer than it has to, so `cut` cycles less make
  // the time one cycle too short. The later ones follow a command
  virtual task wait_cycles(int unsigned cycles);
    waits++;
    if ((mistake == "reset_low" && waits == 1) || (mistake == "cke_low" && waits == 2) || (mistake == "txpr" && waits == 3)) begin made++; cycles -= cut; end
    else if (mistake == "tmod" && skip_looks > 0) cycles = cut;
    else if (mistake == "enabled_early" && skip_looks > 0) cycles = 240 - cut;
    super.wait_cycles(cycles);
  endtask
endclass

class t_driver_mistake extends t_full_start_1600;
  protected ddr_mc_sw_wrong driver;
  protected string          mistake = "none";
  protected int             distance = -1;             // of the time that is too short, in cycles

  `uvm_component_utils(t_driver_mistake)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.power_up_ns = 1000;
    void'($value$plusargs("MISTAKE=%s", mistake));
    ddr_mc_sw::type_id::set_type_override(ddr_mc_sw_wrong::get_type());
  endfunction

  virtual task body();
    int    error, wanted = 0;
    string reports[string] = '{"without_mr5": "DRAM_MRS phy/START_ORDER pins/START_ORDER", "swapped": "DRAM_MRS phy/START_ORDER pins/START_ORDER",
                               "without_zqcl": "phy/START_ORDER", "zqcl_short": "DRAM_CMD phy/CODE pins/CODE", "wrong_cl": "phy/MODE_VALUE pins/MODE_VALUE LATENCY",
                               "reset_low": "phy/RESET_LOW pins/RESET_LOW", "cke_low": "phy/CKE_WAIT pins/CKE_WAIT", "txpr": "phy/TXPR pins/TXPR",
                               "tmod": "phy/TMOD pins/TMOD", "enabled_early": "phy/ENABLE_EARLY", "cke_falls": "DRAM_CKE phy/CKE_DROP pins/CKE_DROP",
                               "command_before_cke": "DRAM_CKE phy/CMD_CKE pins/CMD_CKE", "again": "", "corrected": ""};
    if (!reports.exists(mistake)) `uvm_fatal("TEST", {"+MISTAKE gives an unknown name: ", mistake})
    // tests/sims compares these labels with the reports of the run
    $display("PART %0s: %0s", mistake, reports[mistake]);
    goals.need("the driver made its mistake once");
    if (!$cast(driver, env.sw)) `uvm_fatal("TEST", "the environment has another driver")
    driver.mistake = mistake;
    // Found by measuring. The test measures each time again, and one cycle more or less is an error
    case (mistake)
      "reset_low": driver.cut = 20;
      "cke_low":   driver.cut = 7;
      "txpr":      driver.cut = 8;
      "tmod":      driver.cut = 2;
      default:     driver.cut = 3;
    endcase
    memory.set_row_bits(16);
    env.sw.start(settings, error);
    clk_rst.wait_cycles(3);
    $display("PART end:");
    // The checkers count in clocks, and the block sends in cycles. So the nearest wrong time is one cycle too short
    case (mistake)
      "reset_low":     begin distance = int'((reset_rose - low_from) / 5ns); wanted = 198; end            // at the pins the time is 1.6 cycles longer
      "cke_low":       begin distance = int'((cke_rose - reset_rose) / 5ns); wanted = 199; end
      "txpr":          begin distance = started[0].cycle - cke_at; wanted = (device_limits(1600).txpr - 1) / 4; end
      "tmod":          begin distance = started[7].cycle - started[6].cycle; wanted = (device_limits(1600).tmod - 1) / 4; end
      "enabled_early": begin distance = enabled_at + 1 - started[7].cycle; wanted = (device_limits(1600).tzqinit - 1) / 4; end
      default: ;
    endcase
    `uvm_info("MISTAKE", $sformatf("%0s: made %0d times, a time of %0d cycles, wanted %0d", mistake, driver.made, distance, wanted), UVM_LOW)
    if (wanted > 0 && distance != wanted) `uvm_error("TEST", $sformatf("the time is %0d cycles, and one cycle too few is %0d", distance, wanted))
    goals.hit("the driver made its mistake once", driver.made == (mistake == "corrected" ? 3 : 1));
    if (mistake inside {"again", "corrected"}) four_lines();
  endtask

  protected task four_lines();
    ddr_mc_mirror   mirror = new;
    ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes"), reads = ddr_mc_list_seq::type_id::create("reads");
    goals.need("four lines were read back");
    for (int n = 0; n < 4; n++) begin void'(writes.add(1'b1, n, 32'h1_1000 * n, 2)); void'(reads.add(1'b0, n, 32'h1_1000 * n, 2)); end
    run_axi(writes); mirror.write_all(writes);
    run_axi(reads); mirror.compare_all(reads);
    goals.hit("four lines were read back", mirror.wrong == 0 && reads.items[3].completed());
  endtask
endclass
