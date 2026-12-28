// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The C driver of sw/ in the bench: DPI-C carries its calls there and its register accesses back.
//
// kirimasim lets a C function call an exported task that takes time, so the driver runs as it is. Such a task belongs to a
// package and not to an object. It hands the access to the object `ddr_mc_sw` that has started the call.
package ddr_mc_sw_pkg;
  import uvm_pkg::*;
  import apb_agent_pkg::*;
  `include "uvm_macros.svh"

  typedef enum int {DDR4_1600 = 0, DDR4_2400 = 1} speed_e;

  // Of the C driver (enum ddr_mc_error), in the low 8 bits of its result
  typedef enum int {SW_OK = 0, SW_REFUSED = 1, SW_TIMEOUT = 2, SW_NOT_FOUND = 3, SW_WRONG_STATE = 4, SW_BAD_SETTINGS = 5} sw_error_e;

  // What a test chooses. A value of -1 leaves the one of section 5.3, or the reset value where it names none.
  class ddr_mc_sw_settings extends uvm_object;
    speed_e speed = DDR4_1600;
    int     power_up_ns = 1000;       // in the place of the 200 and 500 us of the steps 1 and 2. -1 waits in full
    int     map_mode = -1, map_rows = -1, max_pass = -1, postpone = -1, trefi = -1;

    `uvm_object_utils(ddr_mc_sw_settings)

    function new(string name = "ddr_mc_sw_settings");
      super.new(name);
    endfunction
  endclass

  // One transfer as it is given. It costs no call of the constraint solver, and any offset is possible.
  class ddr_mc_sw_access extends uvm_sequence #(apb_item);
    apb_item tr;

    `uvm_object_utils(ddr_mc_sw_access)

    function new(string name = "ddr_mc_sw_access");
      super.new(name);
      tr = apb_item::type_id::create("tr");
    endfunction

    function void set(bit write, bit [31:0] addr, bit [31:0] wdata = '0, bit [3:0] strb = '1, int unsigned idle = 0);
      tr.write = write; tr.addr = addr; tr.wdata = write ? wdata : '0; tr.strb = write ? strb : '0; tr.prot = '0; tr.idle = idle;
    endfunction

    virtual task body();
      start_item(tr);
      finish_item(tr);
    endtask
  endclass

  typedef class ddr_mc_sw;
  ddr_mc_sw current;                      // the one whose call of the driver runs

  // The software of a test. One call of the driver runs at a time.
  class ddr_mc_sw extends uvm_component;
    apb_sequencer   sequencer;            // from the environment
    virtual apb_if  vif;
    string          accesses[$];          // of the driver, without a repeated look at STATUS. The chip top has to give the same list

    protected semaphore busy;

    `uvm_component_utils(ddr_mc_sw)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      busy = new(1);
    endfunction

    // The calls of the driver. Each gives the error of the driver, 0 for none ------------------------------------

    task start(ddr_mc_sw_settings settings, output int error);
      take();
      ddr_sw_start(settings.speed, settings.power_up_ns, settings.map_mode, settings.map_rows, settings.max_pass, settings.postpone, settings.trefi, error);
      give("ddr_mc_start", error);
    endtask

    task enable(output int error);
      take(); ddr_sw_enable(error); give("ddr_mc_enable", error);
    endtask

    task disable_block(output int error);
      take(); ddr_sw_disable(error); give("ddr_mc_disable", error);
    endtask

    // A TRFC of -1 is the one of section 5.3
    task refresh(speed_e speed, int count, output int error, input int trfc = -1);
      take(); ddr_sw_refresh(speed, trfc, count, error); give("ddr_mc_refresh", error);
    endtask

    protected task take();
      busy.get(1);
      current = this;
    endtask

    protected function void give(string call, int error);
      sw_error_e kind = sw_error_e'(error & 'hff);
      if (error != 0) `uvm_info("SW_RESULT", $sformatf("%s ended with %s at the offset %h", call, kind.name(), error >> 8), UVM_LOW)
      current = null;
      busy.put(1);
    endfunction

    // The platform of the driver. A test with a planted mistake overrides them -----------------------------------

    virtual task reg_read(bit [31:0] offset, output bit [31:0] value, output bit failed);
      ddr_mc_sw_access access = ddr_mc_sw_access::type_id::create("access");
      access.set(1'b0, offset);
      access.start(sequencer);
      value = access.tr.rdata;
      failed = !access.tr.completed() || access.tr.slverr;
      note($sformatf("read %h %h%s", offset, value, failed ? " failed" : ""));
    endtask

    virtual task reg_write(bit [31:0] offset, bit [31:0] value, output bit failed);
      ddr_mc_sw_access access = ddr_mc_sw_access::type_id::create("access");
      access.set(1'b1, offset, value);
      access.start(sequencer);
      failed = !access.tr.completed() || access.tr.slverr;
      note($sformatf("write %h %h%s", offset, value, failed ? " failed" : ""));
    endtask

    virtual task wait_cycles(int unsigned cycles);
      repeat (cycles) @(vif.cb);
    endtask

    protected function void note(string what);
      if (accesses.size() > 0 && accesses[$] == what) return;
      accesses.push_back(what);
      `uvm_info("SW_ACCESS", what, UVM_HIGH)
    endfunction
  endclass

  // Between C and the object -----------------------------------------------------------------------------------------

  import "DPI-C" context task ddr_sw_start(input int speed, input int power_up_ns, input int map_mode, input int map_rows, input int max_pass,
                                           input int postpone, input int trefi, output int error);
  import "DPI-C" context task ddr_sw_enable(output int error);
  import "DPI-C" context task ddr_sw_disable(output int error);
  import "DPI-C" context task ddr_sw_refresh(input int speed, input int trfc, input int count, output int error);
  export "DPI-C" task ddr_sw_reg_read;
  export "DPI-C" task ddr_sw_reg_write;
  export "DPI-C" task ddr_sw_wait;

  task ddr_sw_reg_read(input int unsigned offset, output int unsigned value, output int failed);
    bit [31:0] data;
    bit        bad;
    current.reg_read(offset, data, bad);
    value = data; failed = int'(bad);
  endtask

  task ddr_sw_reg_write(input int unsigned offset, input int unsigned value, output int failed);
    bit bad;
    current.reg_write(offset, value, bad);
    failed = int'(bad);
  endtask

  task ddr_sw_wait(input int unsigned cycles);
    current.wait_cycles(cycles);
  endtask
endpackage
