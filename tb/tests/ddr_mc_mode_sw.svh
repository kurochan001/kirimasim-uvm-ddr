// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// A platform of the C driver for a test that needs another latency than section 5.3 has. The driver starts the DRAM as it always does. Here its MRS
// commands get other values for some mode registers, and TIM0 to TIM3 and LAT the limits of the test. So no mode register changes after step 6
// of the start (Q-23). A test names this class in a type override in choose().

class ddr_mc_mode_sw extends ddr_mc_sw;
  protected bit        active;                         // 0: the accesses stay as they are
  protected bit [13:0] modes[int];                     // by the number of the mode register
  protected limits_t   limits;

  `uvm_component_utils(ddr_mc_mode_sw)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // For the starts from now on. The checkers have to know both, too
  function void set_start(limits_t l, bit [13:0] mr0, bit [13:0] mr2, ddr_mc_rules rules);
    active = 1'b1; limits = l; modes[0] = mr0; modes[2] = mr2;
    rules.set_mode(0, mr0); rules.set_mode(2, mr2); rules.set_limits(l);
  endfunction

  virtual task reg_write(bit [31:0] offset, bit [31:0] value, output bit failed);
    bit [11:0] at = offset[11:0];
    int        register = int'(value[16:14]);
    if (active && at == R_SW_CMD && value[18:17] == 2'd0 && modes.exists(register)) value[13:0] = modes[register];
    if (active && at >= R_TIM0 && at <= R_LAT) value = limit_word(limits, int'(at - R_TIM0) / 4);
    super.reg_write(offset, value, failed);
  endtask
endclass
