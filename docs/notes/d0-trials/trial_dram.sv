// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// A DRAM at its pins, for the trials of step D0 alone: 2 bank groups of 4 banks, 16 data pins, bursts of 8. It
// follows its own mode registers and holds its content in pages, one row in each. It checks no limits of time.
module trial_dram import trial_pkg::*; (
    input  logic        ck, reset_n, cke, cs_n, act_n, bg,
    input  logic [1:0]  ba, dm_n,
    input  logic [16:0] a,
    inout  wire  [15:0] dq,
    inout  wire  [1:0]  dqs_t, dqs_c
);
  timeunit 1ps; timeprecision 1ps;
  typedef logic [1023:0][15:0] page_t;
  page_t       pages [bit [18:0]];
  int          latency [16] = '{9, 10, 11, 12, 13, 14, 15, 16, 18, 20, 22, 24, 23, 17, 19, 21};
  int          write_latency [8] = '{9, 10, 11, 12, 14, 16, 18, 20};
  int          cl = 0, cwl = 0, n = 0;            // n counts the clocks
  bit          masks = 0, open [8];
  logic [15:0] row [8];

  // Writes: what the strobe brings in each clock from now on. Data that come in another clock are lost
  typedef struct packed {bit wanted; bit [18:0] page; bit [9:0] col;} place_t;
  place_t      take [64];
  int          write_beats = 0;
  always @(dqs_t[0]) if (take[n % 64].wanted && !$isunknown(dqs_t[0])) begin
    automatic place_t at = take[n % 64];
    automatic bit [9:0] col = at.col + !dqs_t[0];
    write_beats++;
    if (!(masks && dm_n[0] === 1'b0)) pages[at.page][col][7:0] = dq[7:0];
    if (!(masks && dm_n[1] === 1'b0)) pages[at.page][col][15:8] = dq[15:8];
  end

  // Reads: what each clock from now on has to show
  bit          busy [64];
  logic [31:0] show [64];
  logic [15:0] dq_o = 'z;
  logic        dqs_o = 'z;
  assign dq = dq_o;
  assign dqs_t = {2{dqs_o}}, dqs_c = {2{dqs_o === 1'bz ? 1'bz : ~dqs_o}};

  always @(posedge ck) if (reset_n === 1'b1 && cke === 1'b1) begin
    automatic bit [2:0] bank = {bg, ba};
    n++;
    take[(n + 63) % 64].wanted = 0;
    if (!cs_n && !act_n) begin
      if (open[bank]) $error("a row of bank %0d is open already", bank);
      open[bank] = 1; row[bank] = a[15:0];
    end else if (!cs_n) case (a[16:14])
      MRS: case ({bg, ba})
        3'd0: cl = latency[{a[6:4], a[2]}];
        3'd2: cwl = write_latency[a[5:3]];
        3'd5: masks = a[10];
        default: ;
      endcase
      PRE: if (a[10]) foreach (open[k]) open[k] = 0; else open[bank] = 0;
      REF: foreach (open[k]) if (open[k]) $error("a refresh while bank %0d is open", k);
      WR, RD: begin
        automatic bit [18:0] page = {bank, row[bank]};
        automatic bit [9:0] col = {a[9:3], 3'b000};
        if (!open[bank]) $error("an access to bank %0d, which is closed", bank);
        if (a[16:14] == WR) for (int i = 0; i < 4; i++) take[(n + cwl + i) % 64] = '{1'b1, page, 10'(col + 2*i)};
        else for (int i = 0; i < 4; i++) begin
          busy[(n + cl + i) % 64] = 1;
          if (pages.exists(page)) show[(n + cl + i) % 64] = {pages[page][col + 2*i + 1], pages[page][col + 2*i]};
          else show[(n + cl + i) % 64] = 'x;
        end
      end
      default: ;
    endcase
    if (busy[n % 64]) begin
      busy[n % 64] = 0;
      dqs_o <= 1'b1; dq_o <= show[n % 64][15:0];
      @(negedge ck);
      dqs_o <= 1'b0; dq_o <= show[n % 64][31:16];
    end else begin
      dq_o <= 'z;
      dqs_o <= busy[(n + 1) % 64] ? 1'b0 : 1'bz;  // the preamble, or the end of the postamble
    end
  end
endmodule
