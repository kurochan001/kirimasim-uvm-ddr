// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// REG-RESET, REG-ACCESS, REG-LIMITS and REG-REFUSED with random accesses. The scoreboard knows for each of them whether the
// block refuses it and what a read returns, and the assertions of the APB interface watch the bus. In the first part the block
// stays disabled and the DRAM in reset. Before the first enable software has to start the DRAM (9.2#1), so the second part begins
// with the start. When it has disabled the block, it puts settings that fit the DRAM back before the next enable (9.2#2).
class t_registers extends ddr_mc_base_test;
  protected bit [31:0] fitting[bit [11:0]];            // the settings that the C driver has written
  protected bit        off;                            // the block is disabled

  `uvm_component_utils(t_registers)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual task body();
    goals.need("a value outside its range was refused"); goals.need("an offset without a register was refused"); goals.need("a write with strobes was refused");
    goals.need("a setting was refused while the block is enabled"); goals.need("each register was read after its reset");
    cfg.apb.err_mode = APB_ERR_TO_SEQ;
    foreach_register(1'b0);
    goals.hit("each register was read after its reset");
    off = 1'b1;
    random_accesses(400, 1'b0);
    foreach_register(1'b1);
    start_dram();
    clk_rst.wait_cycles(ddr_mc_scoreboard::AHEAD + 1);
    for (int offset = R_SCHED; offset <= R_LAT; offset += 4) fitting[12'(offset)] = env.scoreboard.register_value(12'(offset));
    off = 1'b0;
    random_accesses(400, 1'b1);
    if (off) enable_again();
  endtask

  protected task foreach_register(bit both);
    bit        refused;
    bit [31:0] value;
    for (int offset = 0; offset < 'h70; offset += 4) begin
      raw_access(1'b0, 12'(offset), 0, 4'hf, refused, value);
      // A write to SW_CMD would send a command to a DRAM that is not ready for it. t_software does so
      if (both && offset != R_SW_CMD) raw_access(1'b1, 12'(offset), offset inside {R_CTRL, R_PINS} ? 0 : env.scoreboard.register_value(12'(offset)), 4'hf, refused, value);
    end
  endtask

  // The block may be enabled again: with settings that fit, and after the refreshes that the DRAM has missed
  protected task enable_again();
    bit        refused;
    bit [31:0] value;
    int        error;
    env.sw.disable_block(error);                       // CTRL is 0 already. The driver waits until STATUS.BUSY is 0, too
    if (error != 0) `uvm_error("SW_DISABLE", $sformatf("the C driver ended with the error %h", error))
    foreach (fitting[offset]) begin
      raw_access(1'b1, offset, fitting[offset], 4'hf, refused, value);
      if (refused) `uvm_error("SETTING", $sformatf("the disabled block refuses %h at %h", fitting[offset], offset))
    end
    resume_block();
    off = 1'b0;
  endtask

  protected task random_accesses(int count, bit enabled);
    bit        refused, write;
    bit [31:0] value, data;
    bit [11:0] offset;
    bit [3:0]  strb;
    repeat (count) begin
      offset = $urandom_range(9) == 0 ? 12'($urandom) : 12'($urandom_range('h1b) * 4);
      write = $urandom_range(1);
      strb = $urandom_range(9) == 0 ? 4'($urandom) : 4'hf;
      data = near_a_limit(offset);
      if (offset == R_CTRL) data = 32'h0;
      if (offset inside {R_PINS, R_SW_CMD}) write = 1'b0;
      // The enabled block gets a write of 1 or a disable. The disabled one stays so for some accesses, which can change its settings
      if (offset == R_CTRL && write && strb == 4'hf && enabled) begin
        if (off) enable_again();
        else begin
          off = 1'($urandom_range(1));
          raw_access(1'b1, R_CTRL, 32'(!off), 4'hf, refused, value);
        end
        continue;
      end
      raw_access(write, offset, data, strb, refused, value);
      if (!refused) continue;
      goals.hit("an offset without a register was refused", !is_register(offset));
      goals.hit("a write with strobes was refused", is_register(offset) && write && strb != 4'hf);
      goals.hit("a value outside its range was refused", is_register(offset) && write && strb == 4'hf && !values_allowed(offset, data));
      goals.hit("a setting was refused while the block is enabled", write && strb == 4'hf && needs_idle(offset) && values_allowed(offset, data) && env.scoreboard.register_value(R_CTRL) == 1);
    end
  endtask

  // The value that the register has, with one field moved to a random number, or a random word
  protected function bit [31:0] near_a_limit(bit [11:0] offset);
    bit [31:0] now = is_register(offset) ? env.scoreboard.register_value(offset) : 0;
    int        low = 4 * $urandom_range(7);
    if ($urandom_range(3) == 0) return $urandom;
    return now & ~(32'hff << low) | 32'($urandom_range(255)) << low;
  endfunction
endclass

// SW-02: legal commands on a running device, then arbitrary bit patterns in isolation under reset.
class t_software extends ddr_mc_base_test;
  protected bit isolated;
  protected bit [6:0] modes;
  protected bit [1:0] pre;
  protected int calibration, refresh, short_code, decoded[4];

  `uvm_component_utils(t_software)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Decode phase 0 independently of the accepted OP counts. The scoreboard compares the raw pins and issue cycle.
  protected task watch_commands();
    settings_t profile = phy_settings(1600);
    forever begin
      ddr_mc_ports_t s;
      command_t c;
      @(cfg.probe.cb);
      s = cfg.probe.cb.now;
      if (!s.rst_n || s.phy_cs_n[0]) continue;
      c = command_in(s, 0);
      if (!isolated) begin
        bit [2:0] mr = {c.group, c.bank};
        case (c.kind)
          ddr_pkg::MRS: if (mr < 7 && c.a[13:0] == profile.mode[mr]) modes[mr] = 1'b1;
          ddr_pkg::PRECHARGE: if (!c.a[10]) pre[0] = 1'b1;
          ddr_pkg::PRECHARGE_ALL: if (c.a[10]) pre[1] = 1'b1;
          ddr_pkg::ZQCL: if (c.a[10]) calibration++;
          ddr_pkg::REFRESH: refresh++;
          default: ;
        endcase
      end else case (s.phy_a[16:14])
        3'd0: if (c.kind == ddr_pkg::MRS) decoded[0]++;
        3'd1: if (c.kind == ddr_pkg::REFRESH) decoded[1]++;
        3'd2: if (c.kind == (s.phy_a[10] ? ddr_pkg::PRECHARGE_ALL : ddr_pkg::PRECHARGE)) decoded[2]++;
        3'd6: begin
          if (!s.phy_a[10]) begin
            short_code++;
            if (c.kind != ddr_pkg::NONE) `uvm_error("SW_DECODE", "code 6 with A10 low was decoded as a command")
          end
          if (c.kind == (s.phy_a[10] ? ddr_pkg::ZQCL : ddr_pkg::NONE)) decoded[3]++;
        end
        default: ;
      endcase
    end
  endtask

  virtual task body();
    rules_t saved[2];
    bit        refused;
    bit [31:0] value;
    int error;
    cfg.apb.err_mode = APB_ERR_TO_SEQ;
    goals.need("MR0 to MR6, ZQCL, PRE, PREA and REFRESH were decoded with the DRAM running");
    goals.need("code 6 with A10 low was rejected");
    fork watch_commands(); join_none
    start_dram();
    disable_block();
    for (int all_banks = 0; all_banks <= 1; all_banks++) begin
      raw_access(1'b1, R_SW_CMD, 32'd4 << 20 | 32'h4_0000 | 32'(all_banks) << 10, 4'hf, refused, value);
      if (refused) `uvm_error("SW_PRE", "the disabled block refused PRECHARGE")
      clk_rst.wait_cycles(16);
    end
    env.sw.refresh(settings.speed, 1, error, 280);
    if (error != 0) `uvm_error("SW_REFRESH", $sformatf("the C driver ended with the error %h", error))
    goals.hit("MR0 to MR6, ZQCL, PRE, PREA and REFRESH were decoded with the DRAM running", modes == '1 && calibration == 1 && pre == '1 && refresh == 1);
    reset_block(4);
    isolated = 1'b1;
    foreach (saved[at_pins]) begin
      saved[at_pins] = rules.switches(1'(at_pins));
      rules.switch_off(1'(at_pins), rules_t'(1) << CMD_CKE);
    end
    raw_patterns();
    foreach (saved[at_pins]) begin
      rules.set_switches(1'(at_pins), saved[at_pins]);
      if (rules.switches(1'(at_pins)) != saved[at_pins]) `uvm_error("SW_RULES", "the rules were not restored after the raw patterns")
    end
    goals.hit("code 6 with A10 low was rejected", short_code > 0);
    `uvm_info("SW_CODES", $sformatf("legal modes %b, PRE forms %b, ZQCL %0d, REFRESH %0d, raw codes %p, A10 low with code 6 %0d", modes, pre, calibration, refresh, decoded, short_code), UVM_LOW)
  endtask

  protected task raw_patterns();
    bit        refused;
    bit [31:0] value, data;
    int        sent[4] = '{0, 0, 0, 0};
    bit [16:0] zeros[4] = '{0, 0, 0, 0}, ones[4] = '{0, 0, 0, 0};              // of the bits that the block forwards, for each code
    goals.need("each code was sent 100 times, with both values of each bit"); goals.need("a second command was refused while the first one waits"); goals.need("a command went out without a wait");
    raw_access(1'b1, R_INT_ENABLE, 32'h4, 4'hf, refused, value);
    for (int n = 0; n < 60 || sent[0] < 100 || sent[1] < 100 || sent[2] < 100 || sent[3] < 100; n++) begin
      data = $urandom;
      data[31:20] = n % 3 == 0 ? 0 : n < 60 && n % 20 == 1 ? $urandom_range(1200, 256) : $urandom_range(n < 60 ? 40 : 8);
      data[18:17] = 2'(n);
      if (n % 10 == 0) raw_access(1'b1, R_PINS, 32'h2 * $urandom_range(1), 4'hf, refused, value);
      raw_access(1'b1, R_SW_CMD, data, 4'hf, refused, value);
      if (!refused) begin sent[data[18:17]]++; zeros[data[18:17]] |= ~data[16:0]; ones[data[18:17]] |= data[16:0]; end
      goals.hit("a command went out without a wait", !refused && data[31:20] == 0);
      if (refused) goals.hit("a second command was refused while the first one waits");
      // After a long wait it reads STATUS until BUSY is 0. The scoreboard sees it when the wait is cut short, or never ends
      if (n < 60 && n % 20 == 1)
        repeat (longest_wait / 4) begin
          raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value);
          if (!value[0]) break;
        end
      repeat ($urandom_range(3)) raw_access(1'b0, $urandom_range(1) ? R_STATUS : R_INT_STATUS, 0, 4'hf, refused, value);
      if ($urandom_range(2) == 0) raw_access(1'b1, R_INT_STATUS, 32'h4, 4'hf, refused, value);
      if (n == 30) begin
        raw_access(1'b0, R_STAT_REF, 0, 4'hf, refused, value);
        raw_access(1'b1, R_STAT_CLEAR, 1, 4'hf, refused, value);
      end
    end
    clk_rst.wait_cycles(60);
    foreach (sent[code]) if (zeros[code] != '1 || ones[code] != '1 || decoded[code] != sent[code]) return;
    goals.hit("each code was sent 100 times, with both values of each bit");
  endtask
endclass
