// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// What the tests have seen: one covergroup for each covergroup item of the item table, named after it. It gets the ports of each
// cycle from ddr_mc_sampler, and it judges nothing. The scoreboard and ddr_rules say whether a run is right, and only the bins of a
// run that has passed count.
//
// A group with the name of an item and `_unreached` has the bins of the item that no test can hit, each with its reason. They are
// kept apart so that they stay in sight, until a person has decided about them (docs/notes/d6-coverage.md).
//
// Two values come from inside the block, STATUS.REF_DEBT and STATUS.BUSY, because the ports show them only when software reads STATUS. A
// bench that has no block leaves them at X, and then the groups that need them get no sample.
class ddr_mc_coverage extends uvm_component;
  typedef enum int {RO, RW, W1C, WO} access_e;
  typedef enum int {NONE, OFFSET_ODD, PSTRB, BELOW, ABOVE, WRONG_TIME} refusal_e;      // OFFSET_ODD: not a multiple of 4
  typedef enum int {LOW_HALF, HIGH_HALF, UNALIGNED} start_e;
  typedef enum int {IS_FIXED, IS_WRAP, SIZE_0, SIZE_1, SIZE_2, ADDRESS, ADDRESS_AND_ANOTHER} bad_e;
  typedef enum int {RIGHT_ROW, CLOSED, OTHER_ROW} bank_e;
  typedef enum int {NO_TRAFFIC, READS, WRITES, BOTH} traffic_e;
  typedef enum int {NOTHING, AN_ACTIVATE, A_READ, A_WRITE} last_e;
  typedef ddr_mc_distances::path_e path_e;

  uvm_analysis_imp #(ddr_mc_ports_t, ddr_mc_coverage) analysis_export;
  virtual ddr_mc_probe_if vif;

  // ACC-05. An access with more than one reason for a refusal is in no bin, because it does not say which of them the block has seen.
  // The register of an odd offset is the one of its word
  covergroup cg_acc_05 with function sample(bit write, access_e kind, refusal_e reason);
    option.per_instance = 1;
    cp_write: coverpoint write;
    cp_kind: coverpoint kind;
    cp_reason: coverpoint reason;
    x_reason: cross cp_write, cp_kind, cp_reason {
      // These are in cg_acc_05_unreached
      ignore_bins read_as_write = binsof(cp_write) intersect {1'b0} && binsof(cp_reason) intersect {PSTRB, BELOW, ABOVE, WRONG_TIME};
      ignore_bins no_values = binsof(cp_kind) intersect {RO, W1C, WO} && binsof(cp_reason) intersect {BELOW, ABOVE};
      ignore_bins any_time = binsof(cp_kind) intersect {RO, W1C} && binsof(cp_reason) intersect {WRONG_TIME};
    }
  endgroup

  // An offset that the table does not list has no access type
  covergroup cg_acc_05_unlisted with function sample(bit write);
    option.per_instance = 1;
    cp_write: coverpoint write;
  endgroup

  // Section 4.1 refuses a read for its offset alone. Section 4.3 has no limit for a field of the types RO and W1C, and any value is right for WO
  covergroup cg_acc_05_unreached with function sample(bit write, access_e kind, refusal_e reason);
    option.per_instance = 1;
    cp_write: coverpoint write;
    cp_kind: coverpoint kind;
    cp_reason: coverpoint reason;
    x_reason: cross cp_write, cp_kind, cp_reason {
      // These are in cg_acc_05
      ignore_bins every_access = binsof(cp_reason) intersect {NONE, OFFSET_ODD};
      ignore_bins every_write = binsof(cp_write) intersect {1'b1} && binsof(cp_reason) intersect {PSTRB};
      ignore_bins values = binsof(cp_write) intersect {1'b1} && binsof(cp_kind) intersect {RW};
      ignore_bins time_of_command = binsof(cp_write) intersect {1'b1} && binsof(cp_kind) intersect {WO} && binsof(cp_reason) intersect {WRONG_TIME};
    }
  endgroup

  // EN-09, in the cycle of the access that clears CTRL.ENABLE
  covergroup cg_en_09 with function sample(int reads, int writes, int open_banks);
    option.per_instance = 1;
    cp_reads: coverpoint reads { bins none = {0}; bins some = {[1:7]}; bins all = {8}; }
    cp_writes: coverpoint writes { bins none = {0}; bins some = {[1:7]}; bins all = {8}; }
    x_bursts: cross cp_reads, cp_writes;
    cp_open: coverpoint open_banks { bins none = {0}; bins some = {[1:7]}; bins all = {8}; }
  endgroup

  covergroup cg_en_09_debt with function sample(int debt);
    option.per_instance = 1;
    cp_debt: coverpoint debt { bins none = {0}; bins some = {[1:6]}; bins many = {[7:9]}; }
  endgroup

  // AXI-12, for the bursts that the block serves
  covergroup cg_axi_12 with function sample(bit write, int beats, start_e from);
    option.per_instance = 1;
    cp_write: coverpoint write;
    cp_beats: coverpoint beats { bins one = {1}; bins two = {2}; bins few = {[3:15]}; bins sixteen = {16}; bins many = {[17:255]}; bins longest = {256}; }
    cp_start: coverpoint from;
    x_burst: cross cp_write, cp_beats, cp_start;
  endgroup

  // The bursts follow each other in the order of their addresses, a read before a write of the same cycle
  covergroup cg_axi_12_rows with function sample(bit same);
    option.per_instance = 1;
    cp_same: coverpoint same;
  endgroup

  // The strobes of all beats of one write burst, at WLAST. Each class is a point of its own, because one burst can be in two of them
  covergroup cg_axi_12_strobes with function sample(bit full, bit partial, bit gap, bit none);
    option.per_instance = 1;
    cp_full: coverpoint full { bins seen = {1'b1}; }
    cp_partial: coverpoint partial { bins seen = {1'b1}; }        // the first or the last beat has some strobes, but not all
    cp_gap: coverpoint gap { bins seen = {1'b1}; }                // a byte without a strobe stands between two bytes with one
    cp_none: coverpoint none { bins seen = {1'b1}; }
  endgroup

  // PHY-06. The phase of a command and the latency give the phase of its first data slot
  covergroup cg_phy_06 with function sample(bit write, int phase, int latency);
    option.per_instance = 1;
    cp_write: coverpoint write;
    cp_phase: coverpoint phase { bins at[] = {[0:3]}; }
    cp_latency: coverpoint latency % 4 { bins rest[] = {[0:3]}; }
    x_phase: cross cp_write, cp_phase, cp_latency;
  endgroup

  // MAP-03, for each READ and WRITE. That the unused bits are 0 is judged by the scoreboard (SCB_COMMAND)
  covergroup cg_map_03 with function sample(int map_mode, int size, int bank);
    option.per_instance = 1;
    cp_map: coverpoint map_mode { bins mode[] = {[0:2]}; }
    cp_size: coverpoint size { bins rows[] = {[0:2]}; }
    cp_bank: coverpoint bank { bins bank[] = {[0:7]}; }
    x_bank: cross cp_map, cp_size, cp_bank;
  endgroup

  // The bits 0 to 15 are those of the row, and 19 to 25 the bits 3 to 9 of the column
  covergroup cg_map_03_bits with function sample(int map_mode, int size, int number, bit value);
    option.per_instance = 1;
    cp_map: coverpoint map_mode { bins mode[] = {[0:2]}; }
    cp_size: coverpoint size { bins rows[] = {[0:2]}; }
    cp_bit: coverpoint number { bins row[] = {[0:15]}; bins column[] = {[19:25]}; }
    cp_value: coverpoint value;
    x_bit: cross cp_map, cp_size, cp_bit, cp_value {
      ignore_bins no_row_14 = binsof(cp_bit) intersect {14} && binsof(cp_size) intersect {0};
      ignore_bins no_row_15 = binsof(cp_bit) intersect {15} && binsof(cp_size) intersect {0, 1};
    }
  endgroup

  // ORD-07. The requests stand in the order in which they begin to wait, and the last earlier one to the same line counts
  covergroup cg_ord_07 with function sample(bit first_write, bit second_write, int distance, bit first_waits);
    option.per_instance = 1;
    cp_first: coverpoint first_write;
    cp_second: coverpoint second_write;
    cp_distance: coverpoint distance { bins next = {1}; bins near = {[2:4]}; bins far = {[5:16]}; }
    cp_waits: coverpoint first_waits;
    x_pair: cross cp_first, cp_second, cp_distance, cp_waits;
  endgroup

  // CMD-07. Software sends its commands in phase 0 (5.2#3), so MRS and ZQCL stand in no other one. Four commands never come in one
  // cycle, because the design has at most one READ or WRITE, one ACTIVATE and one PRECHARGE (rtl/mc_sched.sv). 5.6#8 allows it
  covergroup cg_cmd_07_count with function sample(int count);
    option.per_instance = 1;
    cp_count: coverpoint count { bins commands[] = {[1:3]}; }
  endgroup

  covergroup cg_cmd_07_kind with function sample(ddr_pkg::command_e kind, int phase);
    option.per_instance = 1;
    cp_kind: coverpoint kind {
      bins kind[] = {ddr_pkg::ACTIVATE, ddr_pkg::READ, ddr_pkg::WRITE, ddr_pkg::PRECHARGE, ddr_pkg::PRECHARGE_ALL, ddr_pkg::REFRESH, ddr_pkg::MRS, ddr_pkg::ZQCL};
    }
    cp_phase: coverpoint phase { bins at[] = {[0:3]}; }
    x_kind: cross cp_kind, cp_phase {
      ignore_bins of_software = binsof(cp_kind) intersect {ddr_pkg::MRS, ddr_pkg::ZQCL} && binsof(cp_phase) intersect {[1:3]};
    }
  endgroup

  // The bank when the request begins to wait, before the commands of that cycle
  covergroup cg_cmd_07_bank with function sample(bit write, bank_e state);
    option.per_instance = 1;
    cp_write: coverpoint write;
    cp_state: coverpoint state;
    x_state: cross cp_write, cp_state;
  endgroup

  covergroup cg_cmd_07_unreached with function sample(int count, ddr_pkg::command_e kind, int phase);
    option.per_instance = 1;
    cp_count: coverpoint count { bins four = {4}; }
    cp_kind: coverpoint kind { option.weight = 0; bins kind[] = {ddr_pkg::MRS, ddr_pkg::ZQCL}; }
    cp_phase: coverpoint phase { option.weight = 0; bins at[] = {[1:3]}; }
    x_kind: cross cp_kind, cp_phase;
  endgroup

  // LIM-08. `over` is the distance minus the limit
  covergroup cg_lim_08 with function sample(path_e path, int over, bit fast);
    option.per_instance = 1;
    cp_path: coverpoint path;
    cp_over: coverpoint over { bins at_limit = {0}; bins one_above = {1}; bins two_or_three = {[2:3]}; bins further = {[4:$]}; }
    cp_fast: coverpoint fast;                          // 0 is DDR4-1600 and 1 is DDR4-2400
    x_path: cross cp_path, cp_over, cp_fast;
  endgroup

  // LIM-09. A sample needs a command that stands right at the limit of one row and of no other one, so this row alone has held it back.
  // The two rows with the constant 4 have no register
  covergroup cg_lim_09 with function sample(path_e path, int limit, int phase);
    option.per_instance = 1;
    cp_path: coverpoint path {
      bins path[] = {[ddr_mc_distances::ACT_COL : ddr_mc_distances::PRE_REF], ddr_mc_distances::RD_RD_L, ddr_mc_distances::WR_WR_L,
                     [ddr_mc_distances::RD_WR : ddr_mc_distances::REF_ANY]};
    }
    cp_rest: coverpoint limit % 4 { bins rest[] = {[0:3]}; }
    cp_phase: coverpoint phase { bins at[] = {[0:3]}; }
    x_path: cross cp_path, cp_rest, cp_phase;
    cp_pre_mrs: coverpoint (path == ddr_mc_distances::PRE_MRS ? 4 * (limit % 4) + phase : -1) { bins rest_0_at_0 = {0}; }
  endgroup

  // From PRECHARGE to MRS or ZQCL. Both commands are those of software and stand in phase 0 (5.2#3), so their distance is a multiple of 4.
  // After a PRECHARGE of its own the block waits for TRP before it gives the control to software (5.1#8)
  covergroup cg_lim_09_unreached with function sample(path_e path, int limit, int phase);
    option.per_instance = 1;
    cp_pre_mrs: coverpoint (path == ddr_mc_distances::PRE_MRS ? 4 * (limit % 4) + phase : -1) { bins four_rests_and_phase[] = {[1:15]}; }
  endgroup

  // REF-09, at the edge at which a refresh of the block leaves the debt. A debt of 9 is no bin of the item
  covergroup cg_ref_09 with function sample(int debt, traffic_e traffic);
    option.per_instance = 1;
    cp_debt: coverpoint debt { bins one = {1}; bins some = {[2:6]}; bins seven = {7}; bins eight = {8}; }
    cp_traffic: coverpoint traffic;
    x_debt: cross cp_debt, cp_traffic;
  endgroup

  covergroup cg_ref_09_banks with function sample(int to_close, last_e last);
    option.per_instance = 1;
    cp_to_close: coverpoint to_close { bins none = {0}; bins some = {[1:7]}; bins all = {8}; }
    cp_last: coverpoint last;
  endgroup

  // The design begins with a REFRESH only when the debt is not 0 (rtl/mc_refresh.sv). 5.8#2 allows it to retire a unit at the edge at which
  // it comes due
  covergroup cg_ref_09_unreached with function sample(traffic_e traffic);
    option.per_instance = 1;
    cp_none_with_tick: coverpoint traffic;
  endgroup

  // BAD-03. A burst with two reasons, none of them the address, counts for its length alone
  covergroup cg_bad_03 with function sample(bit write, bad_e reason);
    option.per_instance = 1;
    cp_write: coverpoint write;
    cp_reason: coverpoint reason;
    x_reason: cross cp_write, cp_reason;
  endgroup

  covergroup cg_bad_03_length with function sample(bit write, int beats);
    option.per_instance = 1;
    cp_write: coverpoint write;
    cp_beats: coverpoint beats { bins one = {1}; bins few = {[2:16]}; bins many = {[17:256]}; }
    x_length: cross cp_write, cp_beats;
  endgroup

  // The state of the bench ------------------------------------------------------------------------------------------------

  typedef struct packed {
    bit        write, waits;
    bit [27:0] line;
  } request_t;                                         // `line` is the address without its last 4 bits

  typedef struct packed {
    burst_t    at;
    bit        refused;
    int        beats;                                  // taken so far
    bit        full, partial, gap, open_gap, any;      // of the strobes so far
  } write_burst_t;

  typedef struct packed {
    bit        known;
    bit [3:0]  debt;
    bit        reads, writes;                          // requests that wait
    bit        tick;                                   // an interval has ended at the edge before this cycle
  } moment_t;

  protected bit              started;                  // before the first reset nothing is specified
  protected bit              in_reset;
  int                        resets;                   // so many so far
  protected int              cycle;
  protected realtime         last_edge;
  protected bit              fast;                     // DDR4-2400. The period of clk says it
  protected bit [31:0]       stored[bit [11:0]];
  protected int              open_reads, open_writes;  // bursts that are outstanding
  protected write_burst_t    need_data[$];
  protected request_t        past[$];                  // the last 16 requests, the latest one first
  protected int              requests;                 // so many so far
  protected int              waiting[bit [26:0]][$];   // by direction and place: the numbers of the requests
  protected int              waits[2];                 // so many wait, by direction
  protected bit              any_row;
  protected bit [15:0]       last_row;                 // of the last burst
  protected bit [7:0]        open_banks;
  protected bit [15:0]       open_row[8];
  protected int              next_tick;                // the first cycle after the end of the interval
  protected bit              refreshing;               // from an enable to the first command of software after the disable
  protected moment_t         moments[5];               // the last ones, by cycle
  protected int              to_close;                 // banks that the PRECHARGE commands before a REFRESH have found open
  protected bit              closing;                  // the last command was a PRECHARGE
  protected last_e           last_work;                // since the REFRESH before
  ddr_mc_distances           distances;
  int unsigned               retired[10][4];           // for the goals of tests: the refreshes by the debt before them and the traffic

  `uvm_component_utils(ddr_mc_coverage)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    analysis_export = new("analysis_export", this);
    distances = new;
    cg_acc_05 = new; cg_acc_05_unlisted = new; cg_acc_05_unreached = new; cg_en_09 = new; cg_en_09_debt = new; cg_axi_12 = new; cg_axi_12_rows = new;
    cg_axi_12_strobes = new; cg_phy_06 = new; cg_map_03 = new; cg_map_03_bits = new; cg_ord_07 = new; cg_cmd_07_count = new; cg_cmd_07_kind = new;
    cg_cmd_07_bank = new; cg_cmd_07_unreached = new; cg_lim_08 = new; cg_lim_09 = new; cg_lim_09_unreached = new; cg_ref_09 = new; cg_ref_09_banks = new;
    cg_ref_09_unreached = new; cg_bad_03 = new; cg_bad_03_length = new;
    forget();
  endfunction

  protected function void forget();
    stored.delete();
    for (int offset = 0; offset < 'h68; offset += 4) stored[12'(offset)] = reset_value(12'(offset));
    open_reads = 0; open_writes = 0; need_data.delete(); past.delete(); requests = 0; waiting.delete(); waits[0] = 0; waits[1] = 0;
    any_row = 1'b0; open_banks = '0; next_tick = -1; refreshing = 1'b0; to_close = 0; closing = 1'b0; last_work = NOTHING;
    foreach (moments[n]) moments[n] = '0;
    distances.clear();
  endfunction

  // One cycle. The handshakes and the access come before the commands of the same cycle, and both change the state at its end
  virtual function void write(ddr_mc_ports_t t);
    cycle++;
    if (last_edge > 0) fast = $realtime - last_edge < 4.0ns;
    last_edge = $realtime;
    if (t.rst_n !== 1'b1) begin
      if (!in_reset) resets++;
      in_reset = 1'b1; started = 1'b1;
      forget();
      return;
    end
    in_reset = 1'b0;
    if (!started) return;
    note_moment();
    if (t.psel === 1'b1 && t.penable === 1'b1 && t.pready === 1'b1) see_access(t.paddr, t.pwrite, t.pwdata, t.pstrb, t.pslverr);
    if (t.arvalid === 1'b1 && t.arready === 1'b1) see_address(1'b0, '{t.arid, t.araddr, t.arlen, t.arsize, t.arburst});
    if (t.awvalid === 1'b1 && t.awready === 1'b1) see_address(1'b1, '{t.awid, t.awaddr, t.awlen, t.awsize, t.awburst});
    if (t.wvalid === 1'b1 && t.wready === 1'b1 && need_data.size() > 0) see_data(t.wstrb);
    if (t.phy_cs_n !== 4'hf) see_commands(t);
    if (t.rvalid === 1'b1 && t.rready === 1'b1 && t.rlast === 1'b1) open_reads--;
    if (t.bvalid === 1'b1 && t.bready === 1'b1) open_writes--;
    if (t.psel === 1'b1 && t.penable === 1'b1 && t.pready === 1'b1 && t.pwrite === 1'b1 && t.pslverr === 1'b0) take_write(t.paddr, t.pwdata);
  endfunction

  // Each burst and each request that it counts has come to its end
  function bit at_rest();
    at_rest = open_reads == 0 && open_writes == 0 && need_data.size() == 0 && waits[0] == 0 && waits[1] == 0;
    foreach (waiting[place]) if (waiting[place].size() != 0) at_rest = 1'b0;
  endfunction

  protected function void note_moment();
    moment_t now = '0;
    now.known = !$isunknown(vif.cb.ref_debt); now.debt = vif.cb.ref_debt;
    now.reads = waits[0] > 0; now.writes = waits[1] > 0;
    if (cycle == next_tick) begin now.tick = refreshing; next_tick += int'(stored[R_REFRESH][12:0]); end
    moments[cycle % 5] = now;
  endfunction

  // Registers ---------------------------------------------------------------------------------------------------------------

  protected static function access_e access_of(bit [11:0] offset);
    case (offset)
      R_INT_STATUS, R_ERR_INFO: return W1C;            // ERR_INFO has fields of the type RO, too
      R_SW_CMD, R_STAT_CLEAR:   return WO;
      R_CTRL, R_PINS, R_SCHED, R_MAP, R_REFRESH, R_TIM0, R_TIM1, R_TIM2, R_TIM3, R_LAT, R_INT_ENABLE: return RW;
      default: return RO;
    endcase
  endfunction

  // Section 4.3, the column Values: whether a field is too small, and whether one is too great
  protected static function void judge_values(bit [11:0] offset, bit [31:0] v, output bit below, output bit above);
    below = 1'b0; above = 1'b0;
    case (offset)
      R_MAP:     above = v[1:0] > 2 || v[5:4] > 2;
      R_REFRESH: below = v[12:0] < 64;
      R_TIM0:    below = v[4:0] < 4 || v[12:8] < 4 || v[21:16] < 16 || v[27:24] < 4;
      R_TIM1:    below = v[6:0] < 20 || v[12:8] < 8 || v[25:16] < 64;
      R_TIM2:    below = v[3:0] < 4 || v[7:4] < 4 || v[13:8] < 16 || v[19:16] < 4;
      R_TIM3:    below = v[3:0] < 1 || v[7:4] < 1 || v[12:8] < 4;
      R_LAT:     begin below = v[4:0] < 9 || v[12:8] < 9; above = v[4:0] > 24 || v[12:8] > 20; end
      default: ;
    endcase
  endfunction

  protected function void see_access(bit [11:0] offset, bit write, bit [31:0] data, bit [3:0] strb, logic refused);
    bit [11:0] word = {offset[11:2], 2'b00};
    bit        odd = offset[1:0] != 0, wrong_strobes = write && strb != 4'hf, below = 1'b0, above = 1'b0, wrong_time = 1'b0;
    int        reasons;
    refusal_e  reason = NONE;
    if (!is_register(word)) begin
      if (!odd && !wrong_strobes) cg_acc_05_unlisted.sample(write);
      return;
    end
    if (write) judge_values(word, data, below, above);
    if (write && (needs_idle(word) || (word == R_CTRL && data[0] && !stored[R_CTRL][0]))) begin
      if ($isunknown(vif.cb.busy)) return;
      wrong_time = stored[R_CTRL][0] || vif.cb.busy;
    end
    reasons = int'(odd) + int'(wrong_strobes) + int'(below) + int'(above) + int'(wrong_time);
    if (reasons > 1 || refused !== 1'(reasons)) return;                      // the scoreboard reports a wrong PSLVERR
    if (odd) reason = OFFSET_ODD; else if (wrong_strobes) reason = PSTRB; else if (below) reason = BELOW; else if (above) reason = ABOVE;
    else if (wrong_time) reason = WRONG_TIME;
    cg_acc_05.sample(write, access_of(word), reason);
    cg_acc_05_unreached.sample(write, access_of(word), reason);
  endfunction

  protected function void take_write(bit [11:0] offset, bit [31:0] data);
    if (offset == R_CTRL && data[0] != stored[R_CTRL][0]) begin
      if (data[0]) begin
        next_tick = cycle + 1 + int'(stored[R_REFRESH][12:0]);
        refreshing = 1'b1; open_banks = '0; to_close = 0; closing = 1'b0; last_work = NOTHING;
      end else begin
        cg_en_09.sample(open_reads, open_writes, $countones(open_banks));
        if (moments[cycle % 5].known) cg_en_09_debt.sample(int'(moments[cycle % 5].debt));
      end
    end
    if (offset == R_SW_CMD) refreshing = 1'b0;
    if (stored_bits(offset) != 0) stored[offset] = data & stored_bits(offset);
  endfunction

  // Bursts and requests -------------------------------------------------------------------------------------------------------

  protected function void see_address(bit write, burst_t at);
    bit outside = !inside_memory(stored[R_MAP][5:4], at.addr), shape = at.burst != INCR, narrow = at.size != 3'd3;
    int beats = int'(at.len) + 1;
    if (write) begin
      write_burst_t b = '0;
      b.at = at; b.refused = outside || shape || narrow; b.full = 1'b1;
      need_data.push_back(b);
      open_writes++;
    end else open_reads++;
    if (outside || shape || narrow) begin
      cg_bad_03_length.sample(write, beats);
      if (outside) cg_bad_03.sample(write, shape || narrow ? ADDRESS_AND_ANOTHER : ADDRESS);
      else if (!narrow) begin if (at.burst == FIXED) cg_bad_03.sample(write, IS_FIXED); else if (at.burst == WRAP) cg_bad_03.sample(write, IS_WRAP); end
      else if (!shape && at.size < 3) cg_bad_03.sample(write, at.size == 0 ? SIZE_0 : at.size == 1 ? SIZE_1 : SIZE_2);
      return;
    end
    cg_axi_12.sample(write, beats, at.addr[2:0] != 0 ? UNALIGNED : at.addr[3] ? HIGH_HALF : LOW_HALF);
    if (any_row) cg_axi_12_rows.sample(at.addr[29:14] == last_row);
    any_row = 1'b1; last_row = at.addr[29:14];         // in every map. A burst stays inside 4 KiB, and so in one row
    if (!write)
      for (int n = 0; n <= (int'(at.addr[3]) + int'(at.len)) / 2; n++) begin_to_wait(1'b0, at.addr[31:4] + 28'(n));
  endfunction

  protected function void see_data(bit [7:0] strb);
    int half = int'(need_data[0].at.addr[3]) + need_data[0].beats;
    bit last = need_data[0].beats == int'(need_data[0].at.len);
    if (!need_data[0].refused) begin
      if (strb != 8'hff) begin
        need_data[0].full = 1'b0;
        if (strb != 0 && (last || need_data[0].beats == 0)) need_data[0].partial = 1'b1;
      end
      for (int k = 0; k < 8; k++)
        if (!strb[k]) need_data[0].open_gap = need_data[0].any;
        else begin need_data[0].any = 1'b1; if (need_data[0].open_gap) need_data[0].gap = 1'b1; end
      if (half % 2 == 1 || last) begin_to_wait(1'b1, need_data[0].at.addr[31:4] + 28'(half / 2));
      if (last) cg_axi_12_strobes.sample(need_data[0].full, need_data[0].partial, need_data[0].gap, !need_data[0].any);
    end
    need_data[0].beats++;
    if (last) void'(need_data.pop_front());
  endfunction

  protected function void begin_to_wait(bit write, bit [27:0] line);
    place_t   place = place_of(stored[R_MAP][1:0], {line, 4'h0});
    bit [2:0] bank = {place.group, place.bank};
    request_t r;
    cg_cmd_07_bank.sample(write, !open_banks[bank] ? CLOSED : open_row[bank] == place.row ? RIGHT_ROW : OTHER_ROW);
    foreach (past[n]) if (past[n].line == line) begin cg_ord_07.sample(past[n].write, write, n + 1, past[n].waits); break; end
    r.write = write; r.waits = 1'b1; r.line = line;
    past.push_front(r);
    if (past.size() > 16) void'(past.pop_back());
    waiting[{write, place}].push_back(requests);
    requests++;
    waits[write]++;
  endfunction

  protected function void end_to_wait(bit write, place_t place);
    int number, age;
    if (!waiting.exists({write, place})) return;       // the scoreboard reports it
    number = waiting[{write, place}].pop_front();
    if (waiting[{write, place}].size() == 0) waiting.delete({write, place});
    waits[write]--;
    age = requests - 1 - number;
    if (age < past.size()) past[age].waits = 1'b0;
  endfunction

  // Commands at the PHY interface ------------------------------------------------------------------------------------------------

  protected function ddr_mc_distances::limits_t limits();
    ddr_mc_distances::limits_t l;
    bit [31:0] tim0 = stored[R_TIM0], tim1 = stored[R_TIM1], tim2 = stored[R_TIM2], tim3 = stored[R_TIM3], lat = stored[R_LAT];
    l.trcd = int'(tim0[4:0]); l.trp = int'(tim0[12:8]); l.tras = int'(tim0[21:16]); l.trtp = int'(tim0[27:24]);
    l.trc = int'(tim1[6:0]); l.twr = int'(tim1[12:8]); l.trfc = int'(tim1[25:16]);
    l.trrd_s = int'(tim2[3:0]); l.trrd_l = int'(tim2[7:4]); l.tfaw = int'(tim2[13:8]); l.tccd_l = int'(tim2[19:16]);
    l.twtr_s = int'(tim3[3:0]); l.twtr_l = int'(tim3[7:4]); l.trtw = int'(tim3[12:8]); l.cwl = int'(lat[12:8]);
    return l;
  endfunction

  protected function void see_commands(ddr_mc_ports_t t);
    ddr_mc_distances::limits_t l = limits();
    int count = 0;
    // A DRAM in reset takes no command, whatever stands at its pins
    if (t.phy_reset_n !== 1'b1 || t.phy_cke !== 1'b1) begin distances.clear(); open_banks = '0; closing = 1'b0; return; end
    for (int phase = 0; phase < 4; phase++) begin
      command_t c;
      bit [2:0] bank;
      if (t.phy_cs_n[phase] === 1'b1) continue;
      c = command_in(t, phase);
      if (c.kind inside {ddr_pkg::NONE, ddr_pkg::DES}) continue;
      count++;
      bank = {c.group, c.bank};
      cg_cmd_07_kind.sample(c.kind, phase);
      cg_cmd_07_unreached.sample(0, c.kind, phase);
      distances.judge(c.kind, bank, 4 * cycle + phase, l);
      see_distances();
      case (c.kind)
        ddr_pkg::ACTIVATE: begin open_banks[bank] = 1'b1; open_row[bank] = c.a[15:0]; last_work = AN_ACTIVATE; closing = 1'b0; end
        ddr_pkg::READ, ddr_pkg::WRITE: begin
          bit     write = c.kind == ddr_pkg::WRITE;
          place_t place = '{open_row[bank], c.group, c.bank, c.a[9:3]};
          cg_phy_06.sample(write, phase, write ? l.cwl : int'(stored[R_LAT][4:0]));
          see_place(place);
          end_to_wait(write, place);
          last_work = write ? A_WRITE : A_READ; closing = 1'b0;
        end
        ddr_pkg::PRECHARGE: begin
          if (!closing) to_close = $countones(open_banks);
          closing = 1'b1; open_banks[bank] = 1'b0;
        end
        ddr_pkg::PRECHARGE_ALL: begin to_close = $countones(open_banks); closing = 1'b1; open_banks = '0; end
        ddr_pkg::REFRESH: begin
          if (refreshing) see_refresh();
          last_work = NOTHING; closing = 1'b0;
        end
        default: ;
      endcase
    end
    cg_cmd_07_count.sample(count);
    if (count == 4) cg_cmd_07_unreached.sample(count, ddr_pkg::NONE, 0);
  endfunction

  protected function void see_distances();
    int one = distances.only_exact();
    for (int p = 0; p < ddr_mc_distances::PATHS; p++)
      if (distances.holds[p] && distances.over[p] >= 0) cg_lim_08.sample(path_e'(p), distances.over[p], fast);
    if (one < 0) return;
    distances.alone[one][distances.limit[one] % 4][distances.phase[one]]++;
    cg_lim_09.sample(path_e'(one), distances.limit[one], distances.phase[one]);
    cg_lim_09_unreached.sample(path_e'(one), distances.limit[one], distances.phase[one]);
  endfunction

  protected function void see_place(place_t place);
    int map_mode = int'(stored[R_MAP][1:0]), size = int'(stored[R_MAP][5:4]);
    cg_map_03.sample(map_mode, size, int'({place.group, place.bank}));
    for (int b = 0; b < 14 + size; b++) cg_map_03_bits.sample(map_mode, size, b, place.row[b]);
    for (int b = 0; b < 7; b++) cg_map_03_bits.sample(map_mode, size, 19 + b, place.column[b]);
  endfunction

  // The unit of a REFRESH leaves the debt at an edge up to 3 cycles before the end of the command's cycle (5.8#2)
  protected function void see_refresh();
    for (int back = 0; back < 4; back++) begin
      moment_t new_one = moments[(cycle - back) % 5], old_one = moments[(cycle - back - 1) % 5];
      if (!new_one.known || !old_one.known) return;
      if (new_one.debt == old_one.debt - 4'd1 || (new_one.tick && new_one.debt == old_one.debt)) begin
        traffic_e traffic = old_one.reads ? (old_one.writes ? BOTH : READS) : old_one.writes ? WRITES : NO_TRAFFIC;
        if (old_one.debt < 10) retired[old_one.debt][traffic]++;
        if (old_one.debt == 0) cg_ref_09_unreached.sample(traffic); else cg_ref_09.sample(int'(old_one.debt), traffic);
        cg_ref_09_banks.sample(closing ? to_close : 0, last_work);
        return;
      end
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    `uvm_info("COVERAGE", $sformatf("per cent of the bins: ACC-05 %0.0f EN-09 %0.0f AXI-12 %0.0f PHY-06 %0.0f MAP-03 %0.0f %0.0f ORD-07 %0.0f CMD-07 %0.0f LIM-08 %0.0f LIM-09 %0.0f REF-09 %0.0f %0.0f BAD-03 %0.0f",
      cg_acc_05.x_reason.get_inst_coverage(), cg_en_09.x_bursts.get_inst_coverage(), cg_axi_12.x_burst.get_inst_coverage(), cg_phy_06.x_phase.get_inst_coverage(),
      cg_map_03.x_bank.get_inst_coverage(), cg_map_03_bits.x_bit.get_inst_coverage(), cg_ord_07.x_pair.get_inst_coverage(), cg_cmd_07_kind.x_kind.get_inst_coverage(),
      cg_lim_08.x_path.get_inst_coverage(), cg_lim_09.x_path.get_inst_coverage(), cg_ref_09.x_debt.get_inst_coverage(), cg_ref_09_banks.get_inst_coverage(), cg_bad_03.x_reason.get_inst_coverage()), UVM_LOW)
  endfunction
endclass
