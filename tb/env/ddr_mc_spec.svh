// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The tables of the specification that the scoreboard rests on, written from its text and from nothing else. The register
// model is generated from the same description as the registers of the RTL, so the limits stand here once more.

// Section 5.4: where a line lies in the DRAM. `column` has the bits 9 to 3 of the column, the others are 0.
typedef struct packed {
  bit [15:0] row;
  bit        group;
  bit [1:0]  bank;
  bit [6:0]  column;
} place_t;

function automatic place_t place_of(bit [1:0] map_mode, bit [31:0] addr);
  case (map_mode)
    2'd0:    return '{addr[29:14], addr[11], addr[13:12], addr[10:4]};
    2'd1:    return '{addr[29:14], addr[4], addr[13:12], addr[11:5]};
    default: return '{addr[29:14], addr[4] ^ addr[16], addr[13:12] ^ addr[15:14], addr[11:5]};
  endcase
endfunction

function automatic bit inside_memory(bit [1:0] map_rows, bit [31:0] addr);
  return 33'(addr) < (33'h1000_0000 << map_rows);      // 256 MiB, 512 MiB or 1 GiB
endfunction

// Section 4.2
typedef enum bit [11:0] {
  R_ID = 12'h000, R_CTRL = 12'h004, R_STATUS = 12'h008, R_PINS = 12'h00c, R_SW_CMD = 12'h010, R_SCHED = 12'h014, R_MAP = 12'h018, R_REFRESH = 12'h01c,
  R_TIM0 = 12'h020, R_TIM1 = 12'h024, R_TIM2 = 12'h028, R_TIM3 = 12'h02c, R_LAT = 12'h030, R_INT_STATUS = 12'h040, R_INT_ENABLE = 12'h044,
  R_ERR_INFO = 12'h048, R_ERR_ADDR = 12'h04c, R_STAT_RD = 12'h050, R_STAT_WR = 12'h054, R_STAT_ACT = 12'h058, R_STAT_REF = 12'h05c,
  R_STAT_CYCLES = 12'h060, R_STAT_CLEAR = 12'h064
} offset_e;

function automatic bit is_register(bit [11:0] offset);
  return offset[1:0] == 2'b00 && (offset inside {[12'h000:12'h030]} || offset inside {[12'h040:12'h064]});
endfunction

// The bits that a write stores
function automatic bit [31:0] stored_bits(bit [11:0] offset);
  case (offset)
    R_CTRL:       return 32'h0000_0001;
    R_PINS:       return 32'h0000_0003;
    R_SCHED:      return 32'h0000_00ff;
    R_MAP:        return 32'h0000_0033;
    R_REFRESH:    return 32'h0007_1fff;
    R_TIM0:       return 32'h0f3f_1f1f;
    R_TIM1:       return 32'h03ff_1f7f;
    R_TIM2:       return 32'h000f_3fff;
    R_TIM3:       return 32'h0000_1fff;
    R_LAT:        return 32'h0000_1f1f;
    R_INT_ENABLE: return 32'h0000_0007;
    default:      return 32'h0;
  endcase
endfunction

function automatic bit [31:0] reset_value(bit [11:0] offset);
  case (offset)
    R_ID:      return 32'hdd40_0100;
    R_SCHED:   return 32'h0000_0010;
    R_MAP:     return {26'h0, 2'h2, 2'h0, 2'h1};
    R_REFRESH: return {13'h0, 3'h7, 3'h0, 13'h618};
    R_TIM0:    return {4'h0, 4'h6, 2'h0, 6'h1c, 3'h0, 5'hb, 3'h0, 5'hb};
    R_TIM1:    return {6'h0, 10'h118, 3'h0, 5'hc, 1'h0, 7'h27};
    R_TIM2:    return {12'h0, 4'h5, 2'h0, 6'h1c, 4'h6, 4'h5};
    R_TIM3:    return {19'h0, 5'h8, 4'h6, 4'h2};
    R_LAT:     return {19'h0, 5'h9, 3'h0, 5'hb};
    default:   return 32'h0;
  endcase
endfunction

// Section 4.3, the column Values. The field at bit `low` with `width` bits
function automatic bit in_range(bit [31:0] value, int low, int width, int first, int last);
  int field = int'((value >> low) & ((32'h1 << width) - 1));
  return field >= first && field <= last;
endfunction

function automatic bit values_allowed(bit [11:0] offset, bit [31:0] v);
  case (offset)
    R_MAP:     return in_range(v, 0, 2, 0, 2) && in_range(v, 4, 2, 0, 2);
    R_REFRESH: return in_range(v, 0, 13, 64, 8191);
    R_TIM0:    return in_range(v, 0, 5, 4, 31) && in_range(v, 8, 5, 4, 31) && in_range(v, 16, 6, 16, 63) && in_range(v, 24, 4, 4, 15);
    R_TIM1:    return in_range(v, 0, 7, 20, 127) && in_range(v, 8, 5, 8, 31) && in_range(v, 16, 10, 64, 1023);
    R_TIM2:    return in_range(v, 0, 4, 4, 15) && in_range(v, 4, 4, 4, 15) && in_range(v, 8, 6, 16, 63) && in_range(v, 16, 4, 4, 15);
    R_TIM3:    return in_range(v, 0, 4, 1, 15) && in_range(v, 4, 4, 1, 15) && in_range(v, 8, 5, 4, 31);
    R_LAT:     return in_range(v, 0, 5, 9, 24) && in_range(v, 8, 5, 9, 20);
    default:   return 1'b1;
  endcase
endfunction

// Section 4.3, the column When: these take a write only while CTRL.ENABLE and STATUS.BUSY are 0
function automatic bit needs_idle(bit [11:0] offset);
  return offset inside {R_PINS, R_SW_CMD, R_SCHED, R_MAP, R_REFRESH, R_TIM0, R_TIM1, R_TIM2, R_TIM3, R_LAT};
endfunction

// Section 2.4: the command in one phase of a cycle
typedef struct packed {
  ddr_pkg::command_e kind;       // NONE for a code that the table does not have, and for X or Z
  bit                group;
  bit [1:0]          bank;
  bit [16:0]         a;
} command_t;

function automatic command_t command_in(ddr_mc_ports_t s, int phase);
  command_t c = '0;
  logic     act_n = s.phy_act_n[phase], bg = s.phy_bg[phase];
  logic [1:0]  ba = s.phy_ba[2*phase +: 2];
  logic [16:0] a = s.phy_a[17*phase +: 17];
  c.kind = ddr_pkg::DES;
  if (s.phy_cs_n[phase] === 1'b1) return c;
  c.kind = ddr_pkg::NONE;
  if ($isunknown({s.phy_cs_n[phase], act_n, bg, ba, a})) return c;
  c.group = bg; c.bank = ba; c.a = a;
  if (!act_n) begin
    if (!a[16]) c.kind = ddr_pkg::ACTIVATE;
  end else
    case (a[16:14])
      3'd0: c.kind = ddr_pkg::MRS;
      3'd1: c.kind = ddr_pkg::REFRESH;
      3'd2: c.kind = a[10] ? ddr_pkg::PRECHARGE_ALL : ddr_pkg::PRECHARGE;
      3'd4: if (a[13:10] == 4'b0100 && a[2:0] == 0) c.kind = ddr_pkg::WRITE;
      3'd5: if (a[13:10] == 4'b0100 && a[2:0] == 0) c.kind = ddr_pkg::READ;
      3'd6: if (a[10]) c.kind = ddr_pkg::ZQCL;
      default: ;
    endcase
  return c;
endfunction
