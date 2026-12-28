// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// A model of one DDR4 SDRAM at its pins: 16 data pins, 2 bank groups of 4 banks, 1024 columns, and 14 to 16 bits of row.
//
// It knows nothing of the bench or of the controller. Burst length, latencies and mask come from the mode registers that it
// gets at the pins, so a controller with another latency reads and writes wrong data. A byte that nobody has written since
// RESET_n is X: section 9.1 of the specification excepts exactly these bytes from being known, and X equals no written value.
//
// It reports what it cannot make sense of, with $error and one of these labels at the start of the text:
//   DRAM_PIN    RESET_n, CKE, CS_n or a pin of a command is X or Z
//   DRAM_CMD    a code that the table of section 2.4 does not have
//   DRAM_CKE    CKE at the wrong time, or a command that is lost because of CKE
//   DRAM_MRS    a mode register that is left out, comes too early, or does not exist
//   DRAM_MODE   a setting that this model does not have
//   DRAM_START  an access before the start is complete, or a start without RESET_n at 0
//   DRAM_BANK   a command to a bank in the wrong state
//   DRAM_ADDR   a row or a column that the model does not serve
//   DRAM_DATA   a WRITE without all its strobes, or with unknown data or mask
// It does not check the limits of time. That is the work of ddr_rules.
//
// A bench may take the DRAM off the pins while it runs, for a test that a DRAM forbids, such as every change of phy_reset_n and
// phy_cke: dram.attached = 1'b0. The model then reports nothing, drives nothing and keeps no state, and the back door writes
// nothing. dram.attached = 1'b1 is a power-up: the content is unknown, and the whole start is due again, with RESET_n at 0 first.
// If RESET_n is 1 at that moment, this is reported. So the switch turns off all rules together, and none for a DRAM in use.
// Leave it at 0 for some time, and do not change it at an edge of CK. The number of the reports runs on, and row_bits stays.
module ddr_dram #(
  parameter int ROW_BITS = 16             // 14, 15 or 16
) (
  ddr4_if pins
);
  timeunit 1ps;                           // so $time is a whole number of ps
  timeprecision 1ps;
  import ddr_pkg::*;

  int row_bits = ROW_BITS;                // a setting, which the bench may change while RESET_n is 0
  bit attached = 1'b1;                    // 0: no DRAM is at the pins. The bench may change it at any time, see above

  // For the bench to look at
  int unsigned reports = 0;               // calls of $error
  int unsigned seen [10];                 // commands since RESET_n was 0, by command_e
  logic [13:0] mode [7];                  // the mode registers, and which of them were written since RESET_n was 0
  bit [6:0]    mode_set;
  int          cl, cwl, al;               // the latencies that they give, in clocks. CL and CWL are 0 before their registers come
  int          wr, tccd_l;                // write recovery and distance in a bank group. The model does not use them
  int          burst;                     // transfers of a burst: 8, 4, or 0 when A12 of the command chooses
  bit          dm_on, out_on;             // the data mask, and the outputs

  // The state. A clock has the number now, modulo 64, which is more than the longest latency and a burst
  logic [16383:0] page [int unsigned];    // one vector for each row of a bank with a written byte. Column C is in the bits from 16 * C on
  bit [5:0]     now;
  bit [7:0]     open, unsure;             // for each bank: a row is open, and after a mistake nobody knows which one
  bit [15:0]    row_of [8];
  bit           was_reset, cke_was, cke_unknown, dll_reset, calibrated;
  bit           no_zqcl_told, no_dll_told, deaf_told;
  bit [6:0]     foreign_mode;             // mode registers whose last value sets something that this model does not have
  bit [6:0]     late_told, never_told;    // mode registers whose absence was reported
  bit [63:0]    rd_on, wr_on;             // clocks in which data of a READ or of a WRITE is on the pins
  logic [31:0]  rd_data [64];             // both transfers of such a clock, the first one in the low half
  bit [5:0]     wr_burst [64];            // the WRITE to which such a clock belongs, and which quarter of it
  bit [1:0]     wr_part [64];
  int           wb_left [64];             // the WRITEs under way, by the clock of the command: clocks with data still to come,
  bit [18:0]    wb_page [64];             // place, bytes, and which bytes stay as they are
  bit [6:0]     wb_line [64];
  logic [127:0] wb_data [64];
  bit [15:0]    wb_keep [64];
  int           wb_lost [64];             // bytes without a strobe
  bit           wb_unknown [64];
  logic [15:0]  dq_out;                   // what the model drives
  logic         dqs_out, dq_on, dqs_on;

  function automatic void report(input string label, input string text);
    reports++;
    $error("%s: %s", label, text);
  endfunction

  function automatic void clear();
    page.delete();
    foreach (seen[i]) seen[i] = 0;
    foreach (mode[i]) mode[i] = 'x;
    foreach (wb_left[i]) wb_left[i] = 0;
    {mode_set, late_told, never_told, foreign_mode, open, unsure, rd_on, wr_on} = '0;
    {cke_was, cke_unknown, dll_reset, calibrated, no_zqcl_told, no_dll_told, deaf_told, dm_on} = '0;
    cl = 0; cwl = 0; al = 0; wr = 0; tccd_l = 0; burst = 8; out_on = 1'b1;
    {dq_on, dqs_on} = '0;
  endfunction
  initial clear();

  // The back door ----------------------------------------------------------------------------------------

  // A line is the 8 columns whose number differs from col in the bits 2 to 0 alone, the lowest one in the lowest bits.
  // Bytes that nobody has written are X, and a write of X makes them so again. high chooses DQ15 to DQ8.
  function automatic logic [127:0] read_line(input bit bg, input bit [1:0] ba, input bit [15:0] row, input bit [9:0] col);
    automatic int unsigned at = 32'({bg, ba, row});
    if (!page.exists(at)) return 'x;
    return page[at][{col[9:3], 7'b0} +: 128];
  endfunction

  function automatic void write_line(input bit bg, input bit [1:0] ba, input bit [15:0] row, input bit [9:0] col, input logic [127:0] value);
    automatic int unsigned at = 32'({bg, ba, row});
    if (!attached) return;
    if (!page.exists(at)) page[at] = 'x;
    page[at][{col[9:3], 7'b0} +: 128] = value;
  endfunction

  function automatic logic [7:0] read_byte(input bit bg, input bit [1:0] ba, input bit [15:0] row, input bit [9:0] col, input bit high);
    automatic int unsigned at = 32'({bg, ba, row});
    if (!page.exists(at)) return 'x;
    return page[at][{col, high, 3'b0} +: 8];
  endfunction

  function automatic void write_byte(input bit bg, input bit [1:0] ba, input bit [15:0] row, input bit [9:0] col, input bit high, input logic [7:0] value);
    automatic int unsigned at = 32'({bg, ba, row});
    if (!attached) return;
    if (!page.exists(at)) page[at] = 'x;
    page[at][{col, high, 3'b0} +: 8] = value;
  endfunction

  // Data of a READ or a WRITE is still to come on the pins
  function automatic bit busy();
    return |rd_on || |wr_on;
  endfunction

  // The mode registers -----------------------------------------------------------------------------------

  // The order of section 5.3
  localparam int ORDER [7] = '{3, 6, 5, 4, 2, 1, 0};
  // The bits of each register that switch on something which neither the block nor this model has, and the reserved ones.
  // Bits that change the electrical side alone, such as the termination, are not among them
  localparam bit [13:0] FOREIGN [7] = '{14'h0088, 14'h28E0, 14'h3107, 14'h21DC, 14'h3DE3, 14'h3A1F, 14'h2380};

  // MR0, the bits 12, 6, 5, 4 and 2. 0 for a code of a latency that LAT.CL cannot have
  function automatic int cl_of(input bit [4:0] code);
    case (code)
      5'd0: return 9;    5'd1: return 10;   5'd2: return 11;   5'd3: return 12;
      5'd4: return 13;   5'd5: return 14;   5'd6: return 15;   5'd7: return 16;
      5'd8: return 18;   5'd9: return 20;   5'd10: return 22;  5'd11: return 24;
      5'd12: return 23;  5'd13: return 17;  5'd14: return 19;  5'd15: return 21;
      default: return 0;
    endcase
  endfunction

  // MR2, the bits 5 to 3
  function automatic int cwl_of(input bit [2:0] code);
    case (code)
      3'd0: return 9;    3'd1: return 10;   3'd2: return 11;   3'd3: return 12;
      3'd4: return 14;   3'd5: return 16;   3'd6: return 18;   default: return 20;
    endcase
  endfunction

  // MR0, the bits 13 and 11 to 9
  function automatic int wr_of(input bit [3:0] code);
    case (code)
      4'd0: return 10;   4'd1: return 12;   4'd2: return 14;   4'd3: return 16;   4'd4: return 18;
      4'd5: return 20;   4'd6: return 24;   4'd7: return 22;   4'd8: return 26;   default: return 0;
    endcase
  endfunction

  function automatic string names(input bit [6:0] registers);
    automatic string text = "";
    foreach (ORDER[i]) if (registers[ORDER[i]]) text = {text, $sformatf(" MR%0d", ORDER[i])};
    return text;
  endfunction

  // A register may be written again, and its last value holds. The order counts for the first writes alone
  function automatic void set_mode(input int number, input bit [13:0] value);
    automatic bit [6:0] skipped = '0;
    automatic bit bad;
    if (number == 7) begin
      report("DRAM_MRS", "there is no MR7");
      return;
    end
    if (|open) report("DRAM_BANK", $sformatf("MRS while the banks %b are open", open));
    for (int i = 0; ORDER[i] != number; i++) skipped[ORDER[i]] = !mode_set[ORDER[i]] && !late_told[ORDER[i]];
    if (|skipped) report("DRAM_MRS", $sformatf("MR%0d comes before%s", number, names(skipped)));
    late_told |= skipped;
    mode[number] = value;
    mode_set[number] = 1'b1;
    bad = |(value & FOREIGN[number]);
    case (number)
      0: begin
        cl = cl_of({value[12], value[6:4], value[2]});
        wr = wr_of({value[13], value[11:9]});
        burst = value[1:0] == 2'd0 ? 8 : value[1:0] == 2'd2 ? 4 : 0;
        dll_reset |= value[8];                                            // once is enough, in any write of MR0
        bad |= cl == 0 || wr == 0 || value[1:0] == 2'd3;
      end
      1: begin
        out_on = !value[12];
        bad |= !value[0] || value[4:3] == 2'd3;                           // without the DLL there is no latency to rely on
      end
      2: cwl = cwl_of(value[5:3]);
      5: dm_on = value[10];
      6: begin
        tccd_l = value[12:10] > 3'd4 ? 0 : 4 + int'(value[12:10]);
        bad |= tccd_l == 0;
      end
      default: ;
    endcase
    if (mode_set[1] && mode_set[0]) al = mode[1][4:3] == 2'd0 ? 0 : cl - int'(mode[1][4:3]);    // none, CL - 1 or CL - 2
    foreign_mode[number] = bad;
    if (bad) report("DRAM_MODE", $sformatf("the model does not have the setting %h of MR%0d", value, number));
  endfunction

  // The end of the start: ZQCL or the first command that belongs after it. Each thing that is missing is reported once
  function automatic void after_modes(input string command);
    automatic bit [6:0] never = ~mode_set & ~never_told;
    if (|never) report("DRAM_MRS", $sformatf("%s comes, and the start has left out%s", command, names(never)));
    never_told |= never;
    if (mode_set[0] && !dll_reset && !no_dll_told) begin
      report("DRAM_MODE", $sformatf("%s comes, and no MR0 has reset the DLL", command));
      no_dll_told = 1'b1;
    end
    if (command == "ZQCL" || calibrated || no_zqcl_told) return;
    report("DRAM_START", $sformatf("%s comes before ZQCL", command));
    no_zqcl_told = 1'b1;
  endfunction

  // Without the whole start the latencies and the content would be a guess, so READ and WRITE have no effect. Its first step is
  // RESET_n at 0, and it does not help that RESET_n at 1 was reported before
  function automatic bit started(input string command);
    if (was_reset && &mode_set && calibrated && dll_reset && foreign_mode == 0) return 1'b1;
    if (!deaf_told) report("DRAM_START", $sformatf("this %s and all later READs and WRITEs have no effect, because the start is not complete", command));
    deaf_told = 1'b1;
    return 1'b0;
  endfunction

  // The commands -----------------------------------------------------------------------------------------

  function automatic void activate(input bit [2:0] bank, input bit [16:0] a);
    after_modes("ACTIVATE");
    unsure[bank] = 1'b0;
    if (open[bank]) begin
      report("DRAM_BANK", $sformatf("ACTIVATE for the bank %0d, whose row %h is open", bank, row_of[bank]));
      unsure[bank] = 1'b1;
    end
    if ((a >> row_bits) != 0) begin
      report("DRAM_ADDR", $sformatf("the row %h has more than %0d bits", a, row_bits));
      unsure[bank] = 1'b1;
    end
    open[bank] = 1'b1;
    row_of[bank] = a[15:0];
  endfunction

  // What READ and WRITE have in common: 1 when the line is known that the command means
  function automatic bit place_known(input string command, input bit [2:0] bank, input bit [16:0] a);
    automatic bit known = open[bank] && !unsure[bank];
    if (!open[bank]) report("DRAM_BANK", $sformatf("%s for the bank %0d, which is closed", command, bank));
    if (a[10]) report("DRAM_CMD", $sformatf("%s with auto precharge, which the model does not do", command));
    if (a[2:0] != 3'd0) begin
      report("DRAM_ADDR", $sformatf("%s for the column %h. The model moves whole lines alone", command, a[9:0]));
      known = 1'b0;
    end
    return known;
  endfunction

  function automatic int clocks_of(input bit a12);
    return burst == 8 || (burst == 0 && a12) ? 4 : 2;
  endfunction

  function automatic void start_read(input bit [2:0] bank, input bit [16:0] a);
    automatic logic [127:0] line = 'x;
    automatic bit [5:0] slot;
    after_modes("READ");
    if (!started("READ")) return;
    if (place_known("READ", bank, a)) begin
      line = read_line(bank[2], bank[1:0], row_of[bank], a[9:0]);
      // Data for this line is still on its way. Nobody can say whether the READ sees it
      if (|wr_on) foreach (wb_left[i]) if (wb_left[i] > 0 && wb_page[i] == {bank, row_of[bank]} && wb_line[i] == a[9:3]) line = 'x;
    end
    if (!out_on) return;
    for (int i = 0; i < clocks_of(a[12]); i++) begin
      slot = now + 6'(cl + al + i);
      rd_data[slot] = rd_on[slot] ? 'x : line[32 * i +: 32];     // two lines at one time spoil each other
      rd_on[slot] = 1'b1;
    end
  endfunction

  function automatic void start_write(input bit [2:0] bank, input bit [16:0] a);
    automatic bit [5:0] slot, b = now;
    after_modes("WRITE");
    if (!started("WRITE")) return;
    if (!place_known("WRITE", bank, a)) return;                  // nothing says which line this would change
    wb_left[b] = clocks_of(a[12]);
    wb_page[b] = {bank, row_of[bank]};
    wb_line[b] = a[9:3];
    wb_keep[b] = '1;
    wb_data[b] = 'x;
    wb_lost[b] = 0;
    wb_unknown[b] = 1'b0;
    for (int i = 0; i < clocks_of(a[12]); i++) begin
      slot = now + 6'(cwl + al + i);
      if (wr_on[slot]) begin                                     // the earlier WRITE loses its transfers to this one
        take(slot, 1'b0, 2'b00, 'x, 'x);
        take(slot, 1'b1, 2'b00, 'x, 'x);
      end
      wr_on[slot] = 1'b1;
      wr_burst[slot] = b;
      wr_part[slot] = 2'(i);
    end
  endfunction

  // One transfer of a WRITE. A byte without a strobe is unknown: the DRAM has stored something, and nobody knows what
  function automatic void take(input bit [5:0] slot, input bit second, input bit [1:0] strobed, input logic [15:0] dq, input logic [1:0] dm_n);
    automatic bit [5:0] b = wr_burst[slot];
    automatic bit [3:0] at;
    for (int i = 0; i < 2; i++) begin
      at = {wr_part[slot], second, 1'(i)};
      if (!strobed[i]) begin
        wb_keep[b][at] = 1'b0;
        wb_lost[b]++;
      end else if (!dm_on || dm_n[i] !== 1'b0) begin
        wb_keep[b][at] = 1'b0;
        wb_data[b][8 * at +: 8] = dm_on && dm_n[i] !== 1'b1 ? 'x : dq[8 * i +: 8];
        wb_unknown[b] |= $isunknown(wb_data[b][8 * at +: 8]);
      end
    end
    if (!second) return;
    wr_on[slot] = 1'b0;
    wb_left[b]--;
    if (wb_left[b] == 0) store(b);
  endfunction

  function automatic void store(input bit [5:0] b);
    automatic logic [127:0] line;
    automatic bit [18:0] at = wb_page[b];
    if (wb_lost[b] > 0)
      report("DRAM_DATA", $sformatf("the WRITE to the row %h of the bank %0d got no strobe for %0d of its bytes", at[15:0], at[18:16], wb_lost[b]));
    if (wb_unknown[b]) report("DRAM_DATA", $sformatf("the WRITE to the row %h of the bank %0d has unknown data or mask", at[15:0], at[18:16]));
    if (&wb_keep[b]) return;
    line = read_line(at[18], at[17:16], at[15:0], {wb_line[b], 3'd0});
    for (int i = 0; i < 16; i++) if (!wb_keep[b][i]) line[8 * i +: 8] = wb_data[b][8 * i +: 8];
    write_line(at[18], at[17:16], at[15:0], {wb_line[b], 3'd0}, line);
  endfunction

  function automatic void obey(input logic act_n, input logic bg, input logic [1:0] ba, input logic [16:0] a);
    automatic command_e command = NONE;
    if ($isunknown({act_n, bg, ba, a})) begin
      report("DRAM_PIN", $sformatf("a command with unknown pins: ACT_n %b, BG %b, BA %b, A %b", act_n, bg, ba, a));
      return;
    end
    if (!act_n) command = ACTIVATE;
    else case (a[16:14])
      3'd0: command = MRS;
      3'd1: command = REFRESH;
      3'd2: command = a[10] ? PRECHARGE_ALL : PRECHARGE;
      3'd4: command = WRITE;
      3'd5: command = READ;
      3'd6: if (a[10]) command = ZQCL;
      default: ;
    endcase
    seen[command]++;
    case (command)
      ACTIVATE:      activate({bg, ba}, a);
      READ:          start_read({bg, ba}, a);
      WRITE:         start_write({bg, ba}, a);
      PRECHARGE:     begin open[{bg, ba}] = 1'b0; unsure[{bg, ba}] = 1'b0; end
      PRECHARGE_ALL: begin open = '0; unsure = '0; end
      REFRESH: begin
        after_modes("REFRESH");
        if (|open) report("DRAM_BANK", $sformatf("REFRESH while the banks %b are open", open));
      end
      MRS:           set_mode(int'({bg, ba}), a[13:0]);
      ZQCL: begin
        after_modes("ZQCL");
        if (|open) report("DRAM_BANK", $sformatf("ZQCL while the banks %b are open", open));
        calibrated = 1'b1;
      end
      default: report("DRAM_CMD", $sformatf("no command has ACT_n 1 and A16 to A14 at %b with A10 at %b", a[16:14], a[10]));
    endcase
  endfunction

  // What the DRAM samples at each rising edge of its clock. CS_n counts only while CKE is 1 and was 1 at the edge before
  function automatic void sample();
    if ($isunknown(pins.cke)) begin
      if (!cke_unknown) report("DRAM_PIN", $sformatf("CKE is %b", pins.cke));
      cke_unknown = 1'b1;
      return;
    end
    cke_unknown = 1'b0;
    if (pins.cke && !cke_was) begin
      if (pins.cs_n !== 1'b1) report("DRAM_CKE", $sformatf("CS_n is %b at the edge at which CKE rises", pins.cs_n));
    end else if (!pins.cke && cke_was) begin
      report("DRAM_CKE", "CKE falls while RESET_n is 1");
    end else if (!pins.cke) begin
      if (pins.cs_n === 1'b0) report("DRAM_CKE", "a command is lost, because CKE is 0");
    end else if ($isunknown(pins.cs_n)) begin
      report("DRAM_PIN", $sformatf("CS_n is %b", pins.cs_n));
    end else if (!pins.cs_n) begin
      obey(pins.act_n, pins.bg, pins.ba, pins.a);
    end
    cke_was = pins.cke;
  endfunction

  // The pins ---------------------------------------------------------------------------------------------

  // A level counts when both pins of a pair show it
  wire       ck = pins.ck_t === 1'b1 && pins.ck_c === 1'b0;
  wire [1:0] dqs_1 = {pins.dqs_t[1] === 1'b1 && pins.dqs_c[1] === 1'b0, pins.dqs_t[0] === 1'b1 && pins.dqs_c[0] === 1'b0};
  wire [1:0] dqs_0 = {pins.dqs_t[1] === 1'b0 && pins.dqs_c[1] === 1'b1, pins.dqs_t[0] === 1'b0 && pins.dqs_c[0] === 1'b1};

  // The strobes of the PHY stand in the middle of its data. An edge goes from one level to the other at one time. A strobe
  // that comes out of Z or X, as the preamble does, is none. The times are whole ps and never real numbers, since these take two
  // times for one when it is late enough. Time 0 is a time like any other, so NEVER says that no level was lost
  localparam longint NEVER = -1;
  bit [1:0]    rose, fell;
  logic [15:0] rise_dq, fall_dq;
  logic [1:0]  rise_dm, fall_dm;
  for (genvar i = 0; i < 2; i++) begin : strobe
    bit [1:0] last = 2'b00;               // the last level: bit 1 for 1, bit 0 for 0
    longint   lost = NEVER;               // when the pair lost it
    always @(dqs_1[i], dqs_0[i], attached) begin
      if (!attached) begin
        {last, rose[i], fell[i]} = '0;
        lost = NEVER;
      end else if (!dqs_1[i] && !dqs_0[i]) lost = longint'($time);
      else begin
        if (lost != NEVER && lost != longint'($time)) last = 2'b00;
        if (dqs_1[i] && last[0]) begin rose[i] = 1'b1; rise_dq[8 * i +: 8] = pins.dq[8 * i +: 8]; rise_dm[i] = pins.dm_n[i]; end
        if (dqs_0[i] && last[1]) begin fell[i] = 1'b1; fall_dq[8 * i +: 8] = pins.dq[8 * i +: 8]; fall_dm[i] = pins.dm_n[i]; end
        last = {dqs_1[i], dqs_0[i]};
        lost = NEVER;
      end
    end
  end

  // The first transfer of a clock comes with the rising edge of ck, the second one with the falling edge. The data of a
  // WRITE is taken half a clock after its strobe, so a strobe may come up to half a clock too early or too late
  always @(posedge ck) if (attached) begin
    if (pins.reset_n === 1'b0) was_reset = 1'b1;
    if (pins.reset_n === 1'b1) begin
      if (wr_on[now]) take(now, 1'b1, fell, fall_dq, fall_dm);
      fell = 2'b00;
      now++;
      sample();
      dq_on = rd_on[now];
      dqs_on = rd_on[now] || rd_on[6'(now + 1)];   // the clock before the data is the preamble, with the strobe at 0
      dqs_out = rd_on[now];
      dq_out = rd_data[now][15:0];
    end
  end

  always @(negedge ck) if (attached && pins.reset_n === 1'b1) begin
    if (wr_on[now]) take(now, 1'b0, rose, rise_dq, rise_dm);
    rose = 2'b00;
    dqs_out = 1'b0;
    dq_out = rd_data[now][31:16];
    rd_on[now] = 1'b0;
  end

  // RESET_n has a new value, or the DRAM finds this value when its power comes
  function automatic void new_reset();
    if (pins.reset_n === 1'b1) begin
      if (!was_reset) report("DRAM_START", "RESET_n is 1, and was not 0 before");
      if (pins.cke !== 1'b0) report("DRAM_CKE", $sformatf("CKE is %b when RESET_n rises", pins.cke));
    end else begin
      if (was_reset && pins.reset_n !== 1'b0) report("DRAM_PIN", $sformatf("RESET_n is %b", pins.reset_n));
      was_reset = pins.reset_n === 1'b0;                          // X may be a reset or none, so a new one is due
      clear();
    end
  endfunction
  always @(pins.reset_n) if (attached) new_reset();

  // The DRAM goes from the pins, or comes to them. It knows nothing from before
  always @(attached) begin
    was_reset = 1'b0;
    clear();
    if (attached) new_reset();
  end

  assign pins.dq    = dq_on ? dq_out : 'z;
  assign pins.dqs_t = dqs_on ? {2{dqs_out}} : 'z;
  assign pins.dqs_c = dqs_on ? {2{!dqs_out}} : 'z;
endmodule
