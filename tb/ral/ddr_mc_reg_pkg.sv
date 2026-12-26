// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Generated from rtl/regs/ddr_mc_regs.toml by scripts/gen_regs.py. Do not edit.
package ddr_mc_reg_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  class ddr_mc_id_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_id_reg)
    rand uvm_reg_field DEVICE, MAJOR, MINOR;
    function new(string name = "ddr_mc_id_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      DEVICE = uvm_reg_field::type_id::create("DEVICE");
      DEVICE.configure(this, 16, 16, "RO", 0, 16'hdd40, 1, 0, 0);
      MAJOR = uvm_reg_field::type_id::create("MAJOR");
      MAJOR.configure(this, 8, 8, "RO", 0, 8'h1, 1, 0, 0);
      MINOR = uvm_reg_field::type_id::create("MINOR");
      MINOR.configure(this, 8, 0, "RO", 0, 8'h0, 1, 0, 0);
    endfunction
  endclass

  class ddr_mc_ctrl_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_ctrl_reg)
    rand uvm_reg_field ENABLE;
    function new(string name = "ddr_mc_ctrl_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      ENABLE = uvm_reg_field::type_id::create("ENABLE");
      ENABLE.configure(this, 1, 0, "RW", 0, 1'h0, 1, 1, 0);
    endfunction
  endclass

  class ddr_mc_status_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_status_reg)
    rand uvm_reg_field BUSY, REF_DEBT;
    function new(string name = "ddr_mc_status_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      BUSY = uvm_reg_field::type_id::create("BUSY");
      BUSY.configure(this, 1, 0, "RO", 1, 1'h0, 1, 0, 0);
      REF_DEBT = uvm_reg_field::type_id::create("REF_DEBT");
      REF_DEBT.configure(this, 4, 4, "RO", 1, 4'h0, 1, 0, 0);
    endfunction
  endclass

  class ddr_mc_pins_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_pins_reg)
    rand uvm_reg_field RESET_N, CKE;
    function new(string name = "ddr_mc_pins_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      RESET_N = uvm_reg_field::type_id::create("RESET_N");
      RESET_N.configure(this, 1, 0, "RW", 0, 1'h0, 1, 1, 0);
      CKE = uvm_reg_field::type_id::create("CKE");
      CKE.configure(this, 1, 1, "RW", 0, 1'h0, 1, 1, 0);
    endfunction
  endclass

  class ddr_mc_sw_cmd_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_sw_cmd_reg)
    rand uvm_reg_field A, BA, BG, OP, WAIT;
    function new(string name = "ddr_mc_sw_cmd_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      A = uvm_reg_field::type_id::create("A");
      A.configure(this, 14, 0, "WO", 0, 14'h0, 0, 1, 0);
      BA = uvm_reg_field::type_id::create("BA");
      BA.configure(this, 2, 14, "WO", 0, 2'h0, 0, 1, 0);
      BG = uvm_reg_field::type_id::create("BG");
      BG.configure(this, 1, 16, "WO", 0, 1'h0, 0, 1, 0);
      OP = uvm_reg_field::type_id::create("OP");
      OP.configure(this, 2, 17, "WO", 0, 2'h0, 0, 1, 0);
      WAIT = uvm_reg_field::type_id::create("WAIT");
      WAIT.configure(this, 12, 20, "WO", 0, 12'h0, 0, 1, 0);
    endfunction
  endclass

  class ddr_mc_sched_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_sched_reg)
    rand uvm_reg_field MAX_PASS;
    function new(string name = "ddr_mc_sched_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      MAX_PASS = uvm_reg_field::type_id::create("MAX_PASS");
      MAX_PASS.configure(this, 8, 0, "RW", 0, 8'h10, 1, 1, 0);
    endfunction
  endclass

  class ddr_mc_map_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_map_reg)
    rand uvm_reg_field MODE, ROWS;
    constraint legal_mode { MODE.value inside {[0:2]}; }
    constraint legal_rows { ROWS.value inside {[0:2]}; }
    function new(string name = "ddr_mc_map_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      MODE = uvm_reg_field::type_id::create("MODE");
      MODE.configure(this, 2, 0, "RW", 0, 2'h1, 1, 1, 0);
      ROWS = uvm_reg_field::type_id::create("ROWS");
      ROWS.configure(this, 2, 4, "RW", 0, 2'h2, 1, 1, 0);
    endfunction
  endclass

  class ddr_mc_refresh_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_refresh_reg)
    rand uvm_reg_field TREFI, POSTPONE;
    constraint legal_trefi { TREFI.value inside {[64:8191]}; }
    function new(string name = "ddr_mc_refresh_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      TREFI = uvm_reg_field::type_id::create("TREFI");
      TREFI.configure(this, 13, 0, "RW", 0, 13'h618, 1, 1, 0);
      POSTPONE = uvm_reg_field::type_id::create("POSTPONE");
      POSTPONE.configure(this, 3, 16, "RW", 0, 3'h7, 1, 1, 0);
    endfunction
  endclass

  class ddr_mc_tim0_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_tim0_reg)
    rand uvm_reg_field TRCD, TRP, TRAS, TRTP;
    constraint legal_trcd { TRCD.value inside {[4:31]}; }
    constraint legal_trp { TRP.value inside {[4:31]}; }
    constraint legal_tras { TRAS.value inside {[16:63]}; }
    constraint legal_trtp { TRTP.value inside {[4:15]}; }
    function new(string name = "ddr_mc_tim0_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      TRCD = uvm_reg_field::type_id::create("TRCD");
      TRCD.configure(this, 5, 0, "RW", 0, 5'hb, 1, 1, 0);
      TRP = uvm_reg_field::type_id::create("TRP");
      TRP.configure(this, 5, 8, "RW", 0, 5'hb, 1, 1, 0);
      TRAS = uvm_reg_field::type_id::create("TRAS");
      TRAS.configure(this, 6, 16, "RW", 0, 6'h1c, 1, 1, 0);
      TRTP = uvm_reg_field::type_id::create("TRTP");
      TRTP.configure(this, 4, 24, "RW", 0, 4'h6, 1, 1, 0);
    endfunction
  endclass

  class ddr_mc_tim1_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_tim1_reg)
    rand uvm_reg_field TRC, TWR, TRFC;
    constraint legal_trc { TRC.value inside {[20:127]}; }
    constraint legal_twr { TWR.value inside {[8:31]}; }
    constraint legal_trfc { TRFC.value inside {[64:1023]}; }
    function new(string name = "ddr_mc_tim1_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      TRC = uvm_reg_field::type_id::create("TRC");
      TRC.configure(this, 7, 0, "RW", 0, 7'h27, 1, 1, 0);
      TWR = uvm_reg_field::type_id::create("TWR");
      TWR.configure(this, 5, 8, "RW", 0, 5'hc, 1, 1, 0);
      TRFC = uvm_reg_field::type_id::create("TRFC");
      TRFC.configure(this, 10, 16, "RW", 0, 10'h118, 1, 1, 0);
    endfunction
  endclass

  class ddr_mc_tim2_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_tim2_reg)
    rand uvm_reg_field TRRD_S, TRRD_L, TFAW, TCCD_L;
    constraint legal_trrd_s { TRRD_S.value inside {[4:15]}; }
    constraint legal_trrd_l { TRRD_L.value inside {[4:15]}; }
    constraint legal_tfaw { TFAW.value inside {[16:63]}; }
    constraint legal_tccd_l { TCCD_L.value inside {[4:15]}; }
    function new(string name = "ddr_mc_tim2_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      TRRD_S = uvm_reg_field::type_id::create("TRRD_S");
      TRRD_S.configure(this, 4, 0, "RW", 0, 4'h5, 1, 1, 0);
      TRRD_L = uvm_reg_field::type_id::create("TRRD_L");
      TRRD_L.configure(this, 4, 4, "RW", 0, 4'h6, 1, 1, 0);
      TFAW = uvm_reg_field::type_id::create("TFAW");
      TFAW.configure(this, 6, 8, "RW", 0, 6'h1c, 1, 1, 0);
      TCCD_L = uvm_reg_field::type_id::create("TCCD_L");
      TCCD_L.configure(this, 4, 16, "RW", 0, 4'h5, 1, 1, 0);
    endfunction
  endclass

  class ddr_mc_tim3_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_tim3_reg)
    rand uvm_reg_field TWTR_S, TWTR_L, TRTW;
    constraint legal_twtr_s { TWTR_S.value inside {[1:15]}; }
    constraint legal_twtr_l { TWTR_L.value inside {[1:15]}; }
    constraint legal_trtw { TRTW.value inside {[4:31]}; }
    function new(string name = "ddr_mc_tim3_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      TWTR_S = uvm_reg_field::type_id::create("TWTR_S");
      TWTR_S.configure(this, 4, 0, "RW", 0, 4'h2, 1, 1, 0);
      TWTR_L = uvm_reg_field::type_id::create("TWTR_L");
      TWTR_L.configure(this, 4, 4, "RW", 0, 4'h6, 1, 1, 0);
      TRTW = uvm_reg_field::type_id::create("TRTW");
      TRTW.configure(this, 5, 8, "RW", 0, 5'h8, 1, 1, 0);
    endfunction
  endclass

  class ddr_mc_lat_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_lat_reg)
    rand uvm_reg_field CL, CWL;
    constraint legal_cl { CL.value inside {[9:24]}; }
    constraint legal_cwl { CWL.value inside {[9:20]}; }
    function new(string name = "ddr_mc_lat_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      CL = uvm_reg_field::type_id::create("CL");
      CL.configure(this, 5, 0, "RW", 0, 5'hb, 1, 1, 0);
      CWL = uvm_reg_field::type_id::create("CWL");
      CWL.configure(this, 5, 8, "RW", 0, 5'h9, 1, 1, 0);
    endfunction
  endclass

  class ddr_mc_int_status_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_int_status_reg)
    rand uvm_reg_field AXI_ERR, REF_LATE, IDLE;
    function new(string name = "ddr_mc_int_status_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      AXI_ERR = uvm_reg_field::type_id::create("AXI_ERR");
      AXI_ERR.configure(this, 1, 0, "W1C", 1, 1'h0, 1, 0, 0);
      REF_LATE = uvm_reg_field::type_id::create("REF_LATE");
      REF_LATE.configure(this, 1, 1, "W1C", 1, 1'h0, 1, 0, 0);
      IDLE = uvm_reg_field::type_id::create("IDLE");
      IDLE.configure(this, 1, 2, "W1C", 1, 1'h0, 1, 0, 0);
    endfunction
  endclass

  class ddr_mc_int_enable_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_int_enable_reg)
    rand uvm_reg_field AXI_ERR, REF_LATE, IDLE;
    function new(string name = "ddr_mc_int_enable_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      AXI_ERR = uvm_reg_field::type_id::create("AXI_ERR");
      AXI_ERR.configure(this, 1, 0, "RW", 0, 1'h0, 1, 1, 0);
      REF_LATE = uvm_reg_field::type_id::create("REF_LATE");
      REF_LATE.configure(this, 1, 1, "RW", 0, 1'h0, 1, 1, 0);
      IDLE = uvm_reg_field::type_id::create("IDLE");
      IDLE.configure(this, 1, 2, "RW", 0, 1'h0, 1, 1, 0);
    endfunction
  endclass

  class ddr_mc_err_info_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_err_info_reg)
    rand uvm_reg_field VALID, OVERFLOW, WRITE, RESP, ID;
    function new(string name = "ddr_mc_err_info_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      VALID = uvm_reg_field::type_id::create("VALID");
      VALID.configure(this, 1, 0, "W1C", 1, 1'h0, 1, 0, 0);
      OVERFLOW = uvm_reg_field::type_id::create("OVERFLOW");
      OVERFLOW.configure(this, 1, 1, "W1C", 1, 1'h0, 1, 0, 0);
      WRITE = uvm_reg_field::type_id::create("WRITE");
      WRITE.configure(this, 1, 4, "RO", 1, 1'h0, 1, 0, 0);
      RESP = uvm_reg_field::type_id::create("RESP");
      RESP.configure(this, 2, 8, "RO", 1, 2'h0, 1, 0, 0);
      ID = uvm_reg_field::type_id::create("ID");
      ID.configure(this, 4, 12, "RO", 1, 4'h0, 1, 0, 0);
    endfunction
  endclass

  class ddr_mc_err_addr_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_err_addr_reg)
    rand uvm_reg_field ADDR;
    function new(string name = "ddr_mc_err_addr_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      ADDR = uvm_reg_field::type_id::create("ADDR");
      ADDR.configure(this, 32, 0, "RO", 1, 32'h0, 1, 0, 0);
    endfunction
  endclass

  class ddr_mc_stat_rd_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_stat_rd_reg)
    rand uvm_reg_field COUNT;
    function new(string name = "ddr_mc_stat_rd_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      COUNT = uvm_reg_field::type_id::create("COUNT");
      COUNT.configure(this, 32, 0, "RO", 1, 32'h0, 1, 0, 0);
    endfunction
  endclass

  class ddr_mc_stat_wr_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_stat_wr_reg)
    rand uvm_reg_field COUNT;
    function new(string name = "ddr_mc_stat_wr_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      COUNT = uvm_reg_field::type_id::create("COUNT");
      COUNT.configure(this, 32, 0, "RO", 1, 32'h0, 1, 0, 0);
    endfunction
  endclass

  class ddr_mc_stat_act_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_stat_act_reg)
    rand uvm_reg_field COUNT;
    function new(string name = "ddr_mc_stat_act_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      COUNT = uvm_reg_field::type_id::create("COUNT");
      COUNT.configure(this, 32, 0, "RO", 1, 32'h0, 1, 0, 0);
    endfunction
  endclass

  class ddr_mc_stat_ref_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_stat_ref_reg)
    rand uvm_reg_field COUNT;
    function new(string name = "ddr_mc_stat_ref_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      COUNT = uvm_reg_field::type_id::create("COUNT");
      COUNT.configure(this, 32, 0, "RO", 1, 32'h0, 1, 0, 0);
    endfunction
  endclass

  class ddr_mc_stat_cycles_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_stat_cycles_reg)
    rand uvm_reg_field COUNT;
    function new(string name = "ddr_mc_stat_cycles_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      COUNT = uvm_reg_field::type_id::create("COUNT");
      COUNT.configure(this, 32, 0, "RO", 1, 32'h0, 1, 0, 0);
    endfunction
  endclass

  class ddr_mc_stat_clear_reg extends uvm_reg;
    `uvm_object_utils(ddr_mc_stat_clear_reg)
    rand uvm_reg_field CLEAR;
    function new(string name = "ddr_mc_stat_clear_reg");
      super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
    virtual function void build();
      CLEAR = uvm_reg_field::type_id::create("CLEAR");
      CLEAR.configure(this, 1, 0, "WO", 0, 1'h0, 0, 1, 0);
    endfunction
  endclass

  class ddr_mc_reg_block extends uvm_reg_block;
    `uvm_object_utils(ddr_mc_reg_block)
    rand ddr_mc_id_reg ID;
    rand ddr_mc_ctrl_reg CTRL;
    rand ddr_mc_status_reg STATUS;
    rand ddr_mc_pins_reg PINS;
    rand ddr_mc_sw_cmd_reg SW_CMD;
    rand ddr_mc_sched_reg SCHED;
    rand ddr_mc_map_reg MAP;
    rand ddr_mc_refresh_reg REFRESH;
    rand ddr_mc_tim0_reg TIM0;
    rand ddr_mc_tim1_reg TIM1;
    rand ddr_mc_tim2_reg TIM2;
    rand ddr_mc_tim3_reg TIM3;
    rand ddr_mc_lat_reg LAT;
    rand ddr_mc_int_status_reg INT_STATUS;
    rand ddr_mc_int_enable_reg INT_ENABLE;
    rand ddr_mc_err_info_reg ERR_INFO;
    rand ddr_mc_err_addr_reg ERR_ADDR;
    rand ddr_mc_stat_rd_reg STAT_RD;
    rand ddr_mc_stat_wr_reg STAT_WR;
    rand ddr_mc_stat_act_reg STAT_ACT;
    rand ddr_mc_stat_ref_reg STAT_REF;
    rand ddr_mc_stat_cycles_reg STAT_CYCLES;
    rand ddr_mc_stat_clear_reg STAT_CLEAR;
    function new(string name = "ddr_mc_reg_block");
      super.new(name, UVM_NO_COVERAGE);
    endfunction

    virtual function void build();
      default_map = create_map("map", 0, 4, UVM_LITTLE_ENDIAN);
      ID = ddr_mc_id_reg::type_id::create("ID");
      ID.configure(this);
      ID.build();
      default_map.add_reg(ID, 'h0, "RO");
      CTRL = ddr_mc_ctrl_reg::type_id::create("CTRL");
      CTRL.configure(this);
      CTRL.build();
      default_map.add_reg(CTRL, 'h4, "RW");
      STATUS = ddr_mc_status_reg::type_id::create("STATUS");
      STATUS.configure(this);
      STATUS.build();
      default_map.add_reg(STATUS, 'h8, "RO");
      PINS = ddr_mc_pins_reg::type_id::create("PINS");
      PINS.configure(this);
      PINS.build();
      default_map.add_reg(PINS, 'hc, "RW");
      SW_CMD = ddr_mc_sw_cmd_reg::type_id::create("SW_CMD");
      SW_CMD.configure(this);
      SW_CMD.build();
      default_map.add_reg(SW_CMD, 'h10, "WO");
      SCHED = ddr_mc_sched_reg::type_id::create("SCHED");
      SCHED.configure(this);
      SCHED.build();
      default_map.add_reg(SCHED, 'h14, "RW");
      MAP = ddr_mc_map_reg::type_id::create("MAP");
      MAP.configure(this);
      MAP.build();
      default_map.add_reg(MAP, 'h18, "RW");
      REFRESH = ddr_mc_refresh_reg::type_id::create("REFRESH");
      REFRESH.configure(this);
      REFRESH.build();
      default_map.add_reg(REFRESH, 'h1c, "RW");
      TIM0 = ddr_mc_tim0_reg::type_id::create("TIM0");
      TIM0.configure(this);
      TIM0.build();
      default_map.add_reg(TIM0, 'h20, "RW");
      TIM1 = ddr_mc_tim1_reg::type_id::create("TIM1");
      TIM1.configure(this);
      TIM1.build();
      default_map.add_reg(TIM1, 'h24, "RW");
      TIM2 = ddr_mc_tim2_reg::type_id::create("TIM2");
      TIM2.configure(this);
      TIM2.build();
      default_map.add_reg(TIM2, 'h28, "RW");
      TIM3 = ddr_mc_tim3_reg::type_id::create("TIM3");
      TIM3.configure(this);
      TIM3.build();
      default_map.add_reg(TIM3, 'h2c, "RW");
      LAT = ddr_mc_lat_reg::type_id::create("LAT");
      LAT.configure(this);
      LAT.build();
      default_map.add_reg(LAT, 'h30, "RW");
      INT_STATUS = ddr_mc_int_status_reg::type_id::create("INT_STATUS");
      INT_STATUS.configure(this);
      INT_STATUS.build();
      default_map.add_reg(INT_STATUS, 'h40, "RW");
      INT_ENABLE = ddr_mc_int_enable_reg::type_id::create("INT_ENABLE");
      INT_ENABLE.configure(this);
      INT_ENABLE.build();
      default_map.add_reg(INT_ENABLE, 'h44, "RW");
      ERR_INFO = ddr_mc_err_info_reg::type_id::create("ERR_INFO");
      ERR_INFO.configure(this);
      ERR_INFO.build();
      default_map.add_reg(ERR_INFO, 'h48, "RW");
      ERR_ADDR = ddr_mc_err_addr_reg::type_id::create("ERR_ADDR");
      ERR_ADDR.configure(this);
      ERR_ADDR.build();
      default_map.add_reg(ERR_ADDR, 'h4c, "RO");
      STAT_RD = ddr_mc_stat_rd_reg::type_id::create("STAT_RD");
      STAT_RD.configure(this);
      STAT_RD.build();
      default_map.add_reg(STAT_RD, 'h50, "RO");
      STAT_WR = ddr_mc_stat_wr_reg::type_id::create("STAT_WR");
      STAT_WR.configure(this);
      STAT_WR.build();
      default_map.add_reg(STAT_WR, 'h54, "RO");
      STAT_ACT = ddr_mc_stat_act_reg::type_id::create("STAT_ACT");
      STAT_ACT.configure(this);
      STAT_ACT.build();
      default_map.add_reg(STAT_ACT, 'h58, "RO");
      STAT_REF = ddr_mc_stat_ref_reg::type_id::create("STAT_REF");
      STAT_REF.configure(this);
      STAT_REF.build();
      default_map.add_reg(STAT_REF, 'h5c, "RO");
      STAT_CYCLES = ddr_mc_stat_cycles_reg::type_id::create("STAT_CYCLES");
      STAT_CYCLES.configure(this);
      STAT_CYCLES.build();
      default_map.add_reg(STAT_CYCLES, 'h60, "RO");
      STAT_CLEAR = ddr_mc_stat_clear_reg::type_id::create("STAT_CLEAR");
      STAT_CLEAR.configure(this);
      STAT_CLEAR.build();
      default_map.add_reg(STAT_CLEAR, 'h64, "WO");
      lock_model();
    endfunction

    // UVM's bit-bash sequence writes any value, and these registers do not accept every value or
    // act on it. Call this after build(), when the model has its full name.
    virtual function void exclude_from_bit_bash();
      exclude(CTRL);
      exclude(SW_CMD);
      exclude(MAP);
      exclude(REFRESH);
      exclude(TIM0);
      exclude(TIM1);
      exclude(TIM2);
      exclude(TIM3);
      exclude(LAT);
      exclude(STAT_CLEAR);
    endfunction

    local function void exclude(uvm_reg rg);
      uvm_resource_db#(bit)::set({"REG::", rg.get_full_name()}, "NO_REG_BIT_BASH_TEST", 1, this);
    endfunction
  endclass
endpackage
