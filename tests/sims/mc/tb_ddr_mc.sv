// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The whole design ddr_mc without UVM: random bursts, or the measures of section 7.2 with +PERF.
//
// This bench belongs to the session that writes the RTL (step D2). It is neither the model of the DRAM nor the checker
// ddr_rules of step D4. The PHY side here only stores lines at their places, and the monitor compares the slots of the
// commands with the table of section 5.7. The scoreboard knows each request: a WRITE has to bring the data of its request,
// and a beat the content that its READ has found. tb_ddr_mc_edges has the resets, the interrupts and the counters.
module tb;
  import mc_check_pkg::*;
  parameter int unsigned QDEPTH = 8;

  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk = ~clk;
  int cycle = 0;   // the number of the cycle that ends at the next rising edge
  always @(posedge clk) cycle <= cycle + 1;
  int checks = 0;

  // The settings ----------------------------------------------------------------------------------

  int trcd, trp, tras, trtp, trc, twr, trfc, trrd_s, trrd_l, tfaw, tccd_l, twtr_s, twtr_l, trtw, cl, cwl, trefi, postpone;
  int map_mode, rows, max_pass, bursts, writes, ready, delay, spread, refused, longest, data_rate, trfc_next, address_rate;

  function automatic int between(int low, int high);
    return $urandom_range(high, low);
  endfunction
  function automatic bit chance(int percent);
    return between(0, 99) < percent;
  endfunction
  function automatic int option(string name, int otherwise);
    int value;
    return $value$plusargs({name, "=%d"}, value) ? value : otherwise;
  endfunction

  function automatic void choose();
    automatic int speed = option("SPEED", 1600);
    if (speed == 1600) begin
      trcd = 11; trp = 11; tras = 28; trtp = 6; trc = 39; twr = 12; trfc = 280; trrd_s = 5; trrd_l = 6; tfaw = 28; tccd_l = 5;
      twtr_s = 2; twtr_l = 6; trtw = 8; cl = 11; cwl = 9; trefi = 1560;
    end else if (speed == 2400) begin
      trcd = 17; trp = 17; tras = 39; trtp = 9; trc = 56; twr = 18; trfc = 421; trrd_s = 7; trrd_l = 8; tfaw = 36; tccd_l = 6;
      twtr_s = 3; twtr_l = 9; trtw = 11; cl = 17; cwl = 12; trefi = 2340;
    end else begin  // any values inside the limits of section 4.3
      trcd = between(4, 31); trp = between(4, 31); tras = between(16, 63); trtp = between(4, 15); trc = between(20, 127); twr = between(8, 31);
      trfc = between(64, 300); trrd_s = between(4, 15); trrd_l = between(4, 15); tfaw = between(16, 63); tccd_l = between(4, 15);
      twtr_s = between(1, 15); twtr_l = between(1, 15); cl = between(9, 24); cwl = between(9, 20);
      if (option("SUMS", 0) != 0) begin cwl = 20; twr = 31; twtr_s = 15; twtr_l = 15; end   // the longest sums of section 5.7
      trtw = between(cl - cwl + 6 > 4 ? cl - cwl + 6 : 4, 31); trefi = between(200, 400);
    end
    if (option("AGAIN", 0) != 0) begin   // the last ACTIVATE commands still count after a disable and an enable
      trcd = 5; trp = 4; tras = 16; trtp = 4; trc = 20; twr = 8; trfc = 64; trrd_s = 4; trrd_l = 6; tfaw = 63; tccd_l = 4;
      twtr_s = 1; twtr_l = 1; cl = 11; cwl = 9; trtw = 8; trefi = 8191;
    end
    trefi    = option("TREFI", trefi);
    trfc     = option("TRFC", trfc);
    trfc_next = option("TRFC_NEXT", 0);   // the value after the disable in the middle of the run
    postpone = option("POSTPONE", between(0, 7));
    map_mode = option("MAP", between(0, 2));
    rows     = option("ROWS", between(0, 2));
    max_pass = option("MAX_PASS", chance(50) ? 16 : between(0, 4));
    bursts   = option("BURSTS", 400);
    writes   = option("WRITES", 50);     // percent
    ready    = option("READY", 80);      // percent of the cycles with RREADY and BREADY
    delay    = option("DELAY", 16);      // the PHY returns a line at most so many cycles after its last slot
    spread   = option("SPREAD", 32);     // blocks of 256 bytes that the bursts go to
    refused  = option("REFUSED", 3);     // percent
    longest  = option("LONGEST", 16);    // beats
    address_rate = option("RATE", 60); // percent of the cycles with a new address, unless the run is fast
    data_rate = option("DATA", 80);      // percent of the cycles with new write data, unless the run is fast
  endfunction

  // The design ------------------------------------------------------------------------------------

  logic [11:0]  paddr = '0;
  logic         psel = 1'b0, penable = 1'b0, pwrite = 1'b0, pready, pslverr, irq;
  logic [31:0]  pwdata = '0, prdata;
  logic [3:0]   pstrb = '0;
  logic [3:0]   arid = '0, awid = '0, rid, bid;
  logic [31:0]  araddr = '0, awaddr = '0;
  logic [7:0]   arlen = '0, awlen = '0, wstrb = '0;
  logic [2:0]   arsize = '0, awsize = '0;
  logic [1:0]   arburst = '0, awburst = '0, rresp, bresp;
  logic         arvalid = 1'b0, arready, awvalid = 1'b0, awready, wvalid = 1'b0, wready, wlast = 1'b0, rvalid, rready = 1'b0, rlast, bvalid, bready = 1'b0;
  logic [63:0]  wdata = '0, rdata;
  logic         phy_reset_n, phy_cke, phy_rddata_valid = 1'b0;
  logic [3:0]   phy_cs_n, phy_act_n, phy_bg, phy_wrdata_en, phy_rddata_en;
  logic [7:0]   phy_ba;
  logic [67:0]  phy_a;
  logic [127:0] phy_wrdata, phy_rddata = '0;
  logic [15:0]  phy_wrdata_mask;

  ddr_mc #(.QDEPTH(QDEPTH)) dut (
    .clk, .rst_n, .paddr, .psel, .penable, .pwrite, .pwdata, .pstrb, .pready, .prdata, .pslverr,
    .s_axi_arid(arid), .s_axi_araddr(araddr), .s_axi_arlen(arlen), .s_axi_arsize(arsize), .s_axi_arburst(arburst), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
    .s_axi_rid(rid), .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rlast(rlast), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
    .s_axi_awid(awid), .s_axi_awaddr(awaddr), .s_axi_awlen(awlen), .s_axi_awsize(awsize), .s_axi_awburst(awburst), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
    .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wlast(wlast), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
    .s_axi_bid(bid), .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
    .phy_reset_n, .phy_cke, .phy_cs_n, .phy_act_n, .phy_bg, .phy_ba, .phy_a, .phy_wrdata_en, .phy_wrdata, .phy_wrdata_mask, .phy_rddata_en,
    .phy_rddata, .phy_rddata_valid, .irq
  );

  // The PHY side: commands, limits and data -------------------------------------------------------

  localparam longint NEVER = -1000000;
  // The distances that the last commands ask for, with the limits of their time: software may change them once the block is idle
  typedef enum int {D_TRC, D_TRP, D_TRRD_S, D_TRRD_L, D_TRCD, D_TRAS, D_TRTP, D_TWR, D_WR_WR_S, D_WR_WR_L, D_RD_RD_S, D_RD_RD_L, D_TRTW, D_TWTR_S, D_TWTR_L, D_KINDS} distance_t;
  distances #(D_KINDS) owed_from = new();
  longint t_refresh = NEVER, last_acts [4];
  int     last_faws [4] = '{default: 0};   // TFAW at the time of each
  int     trfc_then = 0;  // TRFC when the last REFRESH was sent: software may change it once the block is idle
  bit [7:0]  is_open = '0, used = '0;
  bit [15:0] open_row [8];
  bit        own = 1'b0;         // the block sends the commands, not software
  int        reads = 0, writes_sent = 0, activates = 0, refreshes = 0, own_refreshes = 0, exact [string], turns = 0;
  bit        last_was_write = 1'b0;

  initial foreach (last_acts[n]) last_acts[n] = NEVER;

  function automatic void apart(string name, longint from, longint now, int limit);
    checks++;
    if (now - from < limit) $error("LIMIT %s: %0d slots, at least %0d", name, now - from, limit);
    if (now - from == limit) exact[name]++;
  endfunction
  function automatic void kept(string name, distance_t kind, int b, longint now);
    longint left = owed_from.left(kind, b, now);
    checks++;
    if (left > 0) $error("LIMIT %s: %0d slots, at least %0d", name, now - owed_from.from[kind][b], owed_from.least[kind][b]);
    if (left == 0) exact[name]++;
  endfunction

  // The address of a line from its place, the other way round than the table of section 5.4
  function automatic bit [25:0] line_of(bit [2:0] bank, bit [15:0] row, bit [6:0] column);
    bit [1:0] ba = bank[1:0];
    bit       bg = bank[2];
    case (map_mode)
      0: return {row, ba, bg, column};
      1: return {row, ba, column, bg};
      default: return {row, ba ^ row[1:0], column, bg ^ row[2]};
    endcase
  endfunction

  // The requests of each line, numbered in the order of section 5.5, and how many of them the block has taken (asked),
  // got the data of (filled) and sent (sent)
  typedef struct packed {logic [127:0] data; logic [15:0] strb;} write_t;
  typedef struct packed {int number; int part; int order;} read_t;
  write_t       write_of [bit [57:0]];     // by line and number
  read_t        read_of [bit [57:0]];
  int           asked_w [bit [25:0]], filled_w [bit [25:0]], sent_w [bit [25:0]], asked_r [bit [25:0]], sent_r [bit [25:0]];
  int           owed = 0;                  // requests without a command
  int           bare = 0;                  // writes among them whose data has not all come: they do not wait yet (section 1.4)
  waiting_count waits = new();
  int           outstanding_reads = 0, outstanding_writes = 0;   // bursts
  logic [127:0] found [bit [63:0]];        // what a READ has found, by burst and part
  logic [127:0] truth [bit [25:0]], store [bit [25:0]];   // the memory as the requests and as the pins make it

  function automatic int count_of(ref int counts [bit [25:0]], input bit [25:0] line);
    return counts.exists(line) ? counts[line] : 0;
  endfunction

  // A line that nobody has written holds a value of its own, and one line in eight an unknown one (section 9.1)
  function automatic logic [127:0] fresh(bit [25:0] line);
    if (line[5:3] == 3'd5) return 'x;
    return {32'h9e3779b9 * {line, 6'd3}, 32'h9e3779b9 * {line, 6'd2}, 32'h9e3779b9 * {line, 6'd1}, ~{line, 6'd0}};
  endfunction

  // How often a request was passed by younger ones of its direction
  typedef struct packed {int order; int passed;} place_t;
  place_t       line_up [2][$];
  int           order_w [bit [57:0]];
  int           orders = 0, most_passed = 0;
  order_check   one_order = new();         // for the reads and the writes together, by the numbers of orders
  function automatic void leaves(bit write, int order);
    for (int n = 0; n < line_up[write].size(); n++) begin
      if (line_up[write][n].order == order) begin
        checks++;
        if (one_order.serve(write, order, line_up[write][n].passed, max_pass)) $error("PASSED: no order of all requests lets others pass the %s %0d at most %0d times", write ? "write" : "read", order, max_pass);
        tidy();
        line_up[write].delete(n);
        return;
      end
      line_up[write][n].passed++;
      checks++;
      if (line_up[write][n].passed > most_passed) most_passed = line_up[write][n].passed;
      if (line_up[write][n].passed > max_pass) $error("PASSED: a request was passed %0d times, at most %0d", line_up[write][n].passed, max_pass);
    end
  endfunction

  // One order has to suit the reads and the writes together (section 5.5)
  int           last_order_w [bit [25:0]], last_order_r [bit [25:0]];   // of the last command to a line
  function automatic void tidy();
    one_order.forget(line_up[1].size() != 0 ? line_up[1][0].order : orders, line_up[0].size() != 0 ? line_up[0][0].order : orders);
  endfunction
  function automatic void stands_before(bit write, int first, int second);
    checks++;
    if (one_order.put_before(write, first, second)) $error("ORDER: the %s %0d comes after the %s %0d, and no order of all requests allows this", write ? "write" : "read", second, write ? "read" : "write", first);
    tidy();
  endfunction

  typedef struct packed {logic [25:0] place; longint slot; int number;} moving_t;
  moving_t      writing[$], reading[$];
  typedef struct packed {logic [127:0] data; int cycle;} back_t;
  back_t        back[$];
  int           last_back = 0;
  logic [127:0] collect;
  logic [15:0]  collect_mask;

  int          commands_seen = 0, command_at = 0;   // any command, the cycle of the last one and its bits
  logic [19:0] command_bits;
  bit          enable_now = 1'b0;                    // CTRL.ENABLE
  // For duty_over_disable: the first command of the block after a PRECHARGE for a REFRESH is judged in its own cycle
  bit           first_wanted = 1'b0, first_came = 1'b0, first_act, act_wanted;
  int           shuts;
  promise_check refresh_next = new();                // a PRECHARGE was for a REFRESH, which stays so over a disable (Q-38)
  int          sw_owed = 0;                          // writes to SW_CMD without a command
  task automatic command(longint now, logic [2:0] bank, logic act_n, logic [16:0] a);
    logic [2:0] code = a[16:14];
    checks++;
    commands_seen++;
    command_at = cycle;
    command_bits = {bank, a};
    if ($isunknown({act_n, bank, a})) $error("PHY_X: a command has an unknown bit");
    if (!own) begin
      if (sw_owed == 0) $error("SW_CMD: a command that nobody asked for");
      else sw_owed--;
      if (now % 4 != 0) $error("SW_CMD: a command of software in the phase %0d", now % 4);
    end
    apart("TRFC", t_refresh, now, trfc_then);
    if (act_n && code == 3'd2) begin
      bit unused_row = 1'b0;
      for (int b = 0; b < 8; b++) if (is_open[b] && !used[b] && (a[10] || b == 32'(bank))) unused_row = 1'b1;
      if (own) refresh_next.saw(1'b1, unused_row, enable_now, 1'b0);
    end else if (own) begin
      refresh_next.saw(1'b0, 1'b0, enable_now, act_n && code == 3'd1);
      if (first_wanted) begin first_wanted = 1'b0; first_came = 1'b1; first_act = !act_n; end
    end
    if (!act_n) begin
      activates++;
      if (is_open[bank]) $error("STATE: ACTIVATE to the open bank %0d", bank);
      if (a[16] !== 1'b0) $error("PHY_A: phy_a is %h for an ACTIVATE", a);
      kept("TRC", D_TRC, bank, now);
      kept("TRP", D_TRP, bank, now);
      apart("TFAW", last_acts[3], now, last_faws[3]);
      for (int b = 0; b < 8; b++) if (b != 32'(bank)) begin
        if (b[2] == bank[2]) kept("TRRD_L", D_TRRD_L, b, now);
        else kept("TRRD_S", D_TRRD_S, b, now);
      end
      last_acts = '{now, last_acts[0], last_acts[1], last_acts[2]};
      last_faws = '{tfaw, last_faws[0], last_faws[1], last_faws[2]};
      owed_from.owe(D_TRC, bank, now, trc);
      owed_from.owe(D_TRRD_S, bank, now, trrd_s);
      owed_from.owe(D_TRRD_L, bank, now, trrd_l);
      owed_from.owe(D_TRCD, bank, now, trcd);
      owed_from.owe(D_TRAS, bank, now, tras);
      is_open[bank] = 1'b1;
      used[bank] = 1'b0;
      open_row[bank] = a[15:0];
    end else if (code == 3'd4 || code == 3'd5) begin
      bit        write = code == 3'd4;
      bit [25:0] line = line_of(bank, open_row[bank], a[9:3]);
      if (!is_open[bank]) $error("STATE: READ or WRITE to the closed bank %0d", bank);
      if ({a[13:10], a[2:0]} != 7'b0100_000) $error("PHY_A: phy_a is %h for a READ or WRITE", a);
      kept("TRCD", D_TRCD, bank, now);
      for (int b = 0; b < 8; b++) begin
        bit same = b[2] == bank[2];
        if (write) begin
          kept(same ? "WR_WR_L" : "WR_WR_S", same ? D_WR_WR_L : D_WR_WR_S, b, now);
          kept("TRTW", D_TRTW, b, now);
        end else begin
          kept(same ? "RD_RD_L" : "RD_RD_S", same ? D_RD_RD_L : D_RD_RD_S, b, now);
          kept(same ? "TWTR_L" : "TWTR_S", same ? D_TWTR_L : D_TWTR_S, b, now);
        end
      end
      used[bank] = 1'b1;
      if (write != last_was_write) turns++;
      last_was_write = write;
      if (write) begin
        writes_sent++;
        owed_from.owe(D_WR_WR_S, bank, now, 4);
        owed_from.owe(D_WR_WR_L, bank, now, tccd_l);
        owed_from.owe(D_TWTR_S, bank, now, cwl + 4 + twtr_s);
        owed_from.owe(D_TWTR_L, bank, now, cwl + 4 + twtr_l);
        owed_from.owe(D_TWR, bank, now, cwl + 4 + twr);
        begin
          int number = count_of(sent_w, line);
          writing.push_back('{line, now + cwl, number});
          sent_w[line] = number + 1;
          if (number >= count_of(filled_w, line)) $error("REQUEST: a WRITE to the line %h without a request that has its data", {line, 4'h0});
          else begin
            write_t asked = write_of[{line, number}];
            if (!truth.exists(line)) truth[line] = fresh(line);
            for (int k = 0; k < 16; k++) if (asked.strb[k]) truth[line][8*k +: 8] = asked.data[8*k +: 8];
            if (last_order_r.exists(line)) stands_before(1'b1, last_order_r[line], order_w[{line, number}]);
            last_order_w[line] = order_w[{line, number}];
            leaves(1'b1, order_w[{line, number}]);
            owed--; waits.went++;
          end
        end
      end else begin
        reads++;
        owed_from.owe(D_RD_RD_S, bank, now, 4);
        owed_from.owe(D_RD_RD_L, bank, now, tccd_l);
        owed_from.owe(D_TRTW, bank, now, trtw);
        owed_from.owe(D_TRTP, bank, now, trtp);
        reading.push_back('{line, now + cl, 0});
        begin
          int number = count_of(sent_r, line);
          sent_r[line] = number + 1;
          if (number >= count_of(asked_r, line)) $error("REQUEST: a READ of the line %h that nobody asked for", {line, 4'h0});
          else begin
            read_t asked = read_of[{line, number}];
            found[{asked.number, asked.part}] = truth.exists(line) ? truth[line] : fresh(line);
            read_of.delete({line, number});
            if (last_order_w.exists(line)) stands_before(1'b0, last_order_w[line], asked.order);
            last_order_r[line] = asked.order;
            leaves(1'b0, asked.order);
            owed--; waits.went++;
          end
        end
      end
    end else if (code == 3'd2) begin
      for (int b = 0; b < 8; b++) if (is_open[b] && (a[10] || b == 32'(bank))) begin
        kept("TRAS", D_TRAS, b, now);
        kept("TRTP", D_TRTP, b, now);
        kept("TWR", D_TWR, b, now);
        owed_from.owe(D_TRP, b, now, trp);
        is_open[b] = 1'b0;
      end else if (own && !a[10] && b == 32'(bank)) $error("STATE: PRECHARGE of the closed bank %0d", b);
    end else if (code == 3'd1) begin
      refreshes++;
      if (own) own_refreshes++;
      if (is_open != 0) $error("STATE: REFRESH with open banks %b", is_open);
      for (int b = 0; b < 8; b++) begin
        if (own) kept("TRC_REF", D_TRC, b, now);
        if (own) kept("TRP_REF", D_TRP, b, now);
      end
      t_refresh = now;
      trfc_then = trfc;
    end else if (own) $error("STATE: the command code %0d from the block", code);
  endtask

  always @(posedge clk) if (rst_n) begin
    phy_rddata_valid <= #1 1'b0;
    if ($isunknown({phy_cs_n, phy_wrdata_en, phy_rddata_en, arready, awready, wready, rvalid, bvalid, irq, pslverr, phy_reset_n, phy_cke})) $error("X: a control output is unknown");
    for (int p = 0; p < 4; p++) begin
      automatic longint now = 4 * longint'(cycle) + p;
      automatic bit wr_slot = writing.size() != 0 && now >= writing[0].slot;
      automatic bit rd_slot = reading.size() != 0 && now >= reading[0].slot;
      if (!phy_cs_n[p]) command(now, {phy_bg[p], phy_ba[2*p +: 2]}, phy_act_n[p], phy_a[17*p +: 17]);
      checks++;
      if (phy_wrdata_en[p] !== wr_slot) $error("PHY_WR: phy_wrdata_en is %b in the slot %0d", phy_wrdata_en[p], now);
      if (phy_rddata_en[p] !== rd_slot) $error("PHY_RD: phy_rddata_en is %b in the slot %0d", phy_rddata_en[p], now);
      if (wr_slot) begin
        automatic int quarter = 32'(now - writing[0].slot);
        collect[32*quarter +: 32]     = phy_wrdata[32*p +: 32];
        collect_mask[4*quarter +: 4]  = phy_wrdata_mask[4*p +: 4];
        if (quarter == 3) begin
          automatic logic [127:0] line = store.exists(writing[0].place) ? store[writing[0].place] : fresh(writing[0].place);
          automatic bit [57:0]    key = {writing[0].place, writing[0].number};
          checks++;
          if (write_of.exists(key)) begin
            automatic write_t asked = write_of[key];
            for (int k = 0; k < 16; k++) if (collect_mask[k] !== !asked.strb[k] || asked.strb[k] && collect[8*k +: 8] !== asked.data[8*k +: 8])
              $error("WRITE: the byte %0d of the line %h has the data %h and the mask %b", k, {writing[0].place, 4'h0}, collect[8*k +: 8], collect_mask[k]);
            write_of.delete(key);
            order_w.delete(key);
          end
          for (int k = 0; k < 16; k++) if (!collect_mask[k]) line[8*k +: 8] = collect[8*k +: 8];
          store[writing[0].place] = line;
          void'(writing.pop_front());
        end
      end
      if (rd_slot && now == reading[0].slot + 3) begin
        automatic int at = cycle + (delay < 0 ? -delay : between(1, delay));
        if (at <= last_back) at = last_back + 1;
        last_back = at;
        back.push_back('{store.exists(reading[0].place) ? store[reading[0].place] : fresh(reading[0].place), at});
        void'(reading.pop_front());
      end
    end
    // The line stands at the interface in the cycle that begins at this edge
    if (back.size() != 0 && back[0].cycle == cycle + 1) begin
      phy_rddata_valid <= #1 1'b1;
      phy_rddata       <= #1 back[0].data;
      void'(back.pop_front());
    end
  end

  // Refresh: the rules of section 5.8 -------------------------------------------------------------
  //
  // The bench counts the intervals from the enable on and the REFRESH commands at the pins
  int  intervals = 0, since_enable = 0, urgent_for = 0, longest_gap = 0, since_refresh = 0, intervals_at_end = 0;
  int  bare_refreshes = 0;   // REFRESH commands while the only requests are writes without all of their data
  debt_check debt_now = new();
  bit  enabled = 1'b0;
  deadline_check urgent_end = new(), idle_end = new();
  bit  lossy = 1'b0;         // the intervals are shorter than a REFRESH takes
  bit  unfinished = 1'b0;    // a burst or a request was open at the end of the cycle before
  int  bare_by = 0;
  always @(negedge clk) begin
    waits.settle();
    shuts = refresh_next.judge(waits.any());
    if (first_came) begin
      first_came = 1'b0;
      checks++;
      if (first_act !== act_wanted || shuts != 32'(act_wanted) || refresh_next.due)
        $error("DUTY: the first command is an ACTIVATE: %b, expected %b, with %0d reports, and the duty is %b after it", first_act, act_wanted, shuts, refresh_next.due);
    end else if (shuts != 0) $error("SHUT: a PRECHARGE for a REFRESH, and then another command");
    unfinished = outstanding_reads + outstanding_writes + owed != 0;
    bare_by    = bare;
  end
  // The values of the cycle before, for the rule about requests that wait
  bit     debt_before = 1'b0, refresh_before = 1'b0;
  longint rest_before = 0;
  always @(posedge clk) if (rst_n) begin
    automatic bit any = 1'b0, seen_refresh = 1'b0, working;
    automatic longint rest_until = (t_refresh + longint'(trfc_then) + 3) / 4 - 1;   // the last cycle of TRFC
    for (int p = 0; p < 4; p++) if (!phy_cs_n[p]) begin
      if (!phy_act_n[p] || phy_a[17*p + 14 +: 3] inside {3'd4, 3'd5}) any = 1'b1;
      if (phy_act_n[p] && phy_a[17*p + 14 +: 3] == 3'd1) seen_refresh = 1'b1;
    end
    working = enable_now || unfinished;
    if (own && !lossy) begin
      checks++;
      if (debt_now.step(32'(dut.debt), intervals, seen_refresh, enabled && working)) $error("DEBT: %0d, expected %0d to %0d", debt_now.was, debt_now.least, debt_now.most);

      since_refresh++;
      if (since_refresh > longest_gap) longest_gap = since_refresh;
      checks++;
      if (trfc / 4 + 40 < trefi && since_refresh >= 9 * trefi) $error("REFRESH: 9 intervals without a REFRESH");
      if (seen_refresh) since_refresh = 0;

      urgent_for = dut.debt > postpone ? urgent_for + 1 : 0;   // 1 in the first cycle after the edge
      if (urgent_for >= 3 && any) $error("URGENT: a command for a request in the cycle %0d of an urgent refresh", urgent_for);

      if (urgent_end.step(cycle, urgent_for != 0, 1'b0, seen_refresh, rest_until)) $error("REFRESH: an urgent refresh waits for more than 40 cycles");
      if (idle_end.step(cycle - 1, debt_before, waits.any(), refresh_before, rest_before)) $error("REFRESH: none in 40 cycles without a request");
      if (refresh_before && bare_by != 0 && !waits.any()) bare_refreshes++;
    end
    debt_before    = dut.debt != 0;
    refresh_before = seen_refresh;
    rest_before    = rest_until;
    if (own && enabled) begin
      since_enable++;
      if (since_enable % trefi == 0) intervals++;
    end
    if (working) intervals_at_end = intervals;
  end

  // The registers ---------------------------------------------------------------------------------

  task automatic apb(input logic write, input logic [11:0] address, input logic [31:0] data, output logic [31:0] value);
    @(posedge clk) #1;
    psel = 1'b1; penable = 1'b0; pwrite = write; paddr = address; pwdata = data; pstrb = write ? 4'hf : 4'h0;
    @(posedge clk) #1 penable = 1'b1;
    @(posedge clk);
    value = prdata;
    checks++;
    if (pslverr !== 1'b0 || pready !== 1'b1) $error("APB: the access to %h with %h was refused", address, data);
    #1 psel = 1'b0; penable = 1'b0;
  endtask
  task automatic put(logic [11:0] address, logic [31:0] data);
    logic [31:0] none;
    apb(1'b1, address, data, none);
    if (address == 12'h010) sw_owed++;
    if (address == 12'h004) enable_now = data[0];
  endtask
  task automatic expect_value(string what, logic [11:0] address, logic [31:0] expected, logic [31:0] care = '1);
    logic [31:0] value;
    apb(1'b0, address, 32'd0, value);
    checks++;
    if ((value & care) !== (expected & care)) $error("REGISTER %s: %h, expected %h", what, value, expected);
  endtask
  // STATUS.BUSY is 1 while a burst is outstanding, and while a command of software is under way (section 5.1)
  int busy_until = 0;   // the last cycle of the wait after the last command of software
  task automatic poll();
    logic [31:0] status;
    logic [3:0] debt_read;
    bit work;
    @(posedge clk) #1;
    psel = 1'b1; penable = 1'b0; pwrite = 1'b0; paddr = 12'h008; pstrb = 4'h0;
    @(posedge clk) #1 penable = 1'b1;
    #1 work = outstanding_reads + outstanding_writes != 0;
    @(posedge clk);
    status = prdata;
    debt_read = dut.debt;
    checks++;
    if (status[7:4] !== debt_read) $error("REF_DEBT: %0d, expected %0d", status[7:4], debt_read);
    if (work && !status[0]) $error("BUSY: 0 with %0d reads and %0d writes outstanding", outstanding_reads, outstanding_writes);
    if (!own && status[0] !== (cycle <= busy_until) && (status[0] === 1'b0 || cycle > busy_until + 4)) $error("BUSY: %b in the cycle %0d, a command of software waits until %0d", status[0], cycle, busy_until);
    #1 psel = 1'b0; penable = 1'b0;
  endtask

  // A command of software with a random wait. BUSY has to follow it exactly to its end.
  task automatic software(logic [1:0] op, logic [2:0] bank, logic [13:0] a);
    int wait_cycles = between(0, 9), sent = commands_seen, from = cycle;
    put(12'h010, {12'(wait_cycles), 1'b0, op, bank[2], bank[1:0], a});
    from = cycle;
    busy_until = cycle + 4 + wait_cycles;                  // until the command shows its place
    fork
      begin
        while (commands_seen == sent) @(posedge clk);
        checks++;
        if (command_at - from > 4) $error("SW_CMD: the command stands in the cycle %0d after the write", command_at - from);
        if (command_bits !== {bank, op == 2'd0 ? 3'd0 : op == 2'd1 ? 3'd1 : op == 2'd2 ? 3'd2 : 3'd6, a}) $error("SW_CMD: %h", command_bits);
        busy_until = command_at + wait_cycles;
      end
      repeat (wait_cycles / 2 + 5) poll();
    join
  endtask

  task automatic until_idle();
    logic [31:0] status;
    int tries = 0;
    do begin
      apb(1'b0, 12'h008, 32'd0, status);
      tries++;
    end while (status[0] && tries < 20000);
    if (status[0]) $fatal(1, "BUSY: STATUS.BUSY stays 1");
  endtask

  task automatic put_tim0();
    put(12'h020, {4'd0, 4'(trtp), 2'd0, 6'(tras), 3'd0, 5'(trp), 3'd0, 5'(trcd)});
  endtask
  task automatic put_tim1();
    put(12'h024, {6'd0, 10'(trfc), 3'd0, 5'(twr), 1'd0, 7'(trc)});
  endtask
  task automatic put_tim2();
    put(12'h028, {12'd0, 4'(tccd_l), 2'd0, 6'(tfaw), 4'(trrd_l), 4'(trrd_s)});
  endtask
  task automatic put_tim3();
    put(12'h02C, {19'd0, 5'(trtw), 4'(twtr_l), 4'(twtr_s)});
  endtask

  bit irq_on = 1'b1;   // INT_ENABLE.IDLE. The conditions of section 7.1 want the reset value, 0
  // The start without its long waits. No model looks at them here.
  task automatic start();
    put(12'h00C, 32'h1);
    put(12'h00C, 32'h3);
    put(12'h010, {12'd2, 1'b0, 2'd0, 1'b0, 2'd3, 14'h0000});   // MRS to MR3
    until_idle();
    put(12'h010, {12'd4, 1'b0, 2'd3, 1'b0, 2'd0, 14'h0400});   // ZQCL
    until_idle();
    for (int n = 0; n < 8; n++) software(2'(3 * (n % 2)), 3'($urandom_range(6)), 14'($urandom) | 14'h0400);
    put(12'h014, 32'(max_pass));
    put(12'h018, {26'd0, 2'(rows), 2'd0, 2'(map_mode)});
    put(12'h01C, {13'd0, 3'(postpone), 3'd0, 13'(trefi)});
    put_tim0();
    put_tim1();
    put_tim2();
    put_tim3();
    put(12'h030, {19'd0, 5'(cwl), 3'd0, 5'(cl)});
    put(12'h044, 32'(irq_on) << 2);
    enable();
  endtask
  // An enable as early as the block takes one: it refuses the write as long as BUSY is 1 (section 4.3), and software tries again
  task automatic enable_soon();
    bit refused = 1'b1;
    @(posedge clk) #1;
    while (refused) begin
      psel = 1'b1; penable = 1'b0; pwrite = 1'b1; paddr = 12'h004; pwdata = 32'h1; pstrb = 4'hf;
      @(posedge clk) #1 penable = 1'b1;
      @(posedge clk) refused = pslverr;
      checks++;
      if (refused !== dut.busy) $error("APB: PSLVERR is %b for an enable, and BUSY is %b", refused, dut.busy);
      #1;
    end
    psel = 1'b0; penable = 1'b0; enable_now = 1'b1;
    begin_work();
  endtask
  task automatic enable();
    put(12'h004, 32'h1);
    begin_work();
  endtask
  function automatic void begin_work();
    own = 1'b1; enabled = 1'b1; since_enable = 0; intervals = 0; own_refreshes = 0; since_refresh = 0;
    debt_now.clear(); urgent_end.due = 1'b0; idle_end.due = 1'b0;
  endfunction


  // The end of the work: every request has its command, all banks are closed, and each refresh that was due was sent
  task automatic end_of_work();
    until_idle();
    enabled = 1'b0;
    checks++;
    if (is_open != 0) $error("END: the banks %b are open", is_open);
    if (own_refreshes < intervals_at_end || own_refreshes > intervals) $error("END: %0d REFRESH commands for %0d to %0d intervals", own_refreshes, intervals_at_end, intervals);
    if (owed != 0 || bare != 0) $error("END: %0d requests have no command, and %0d writes no data", owed, bare);
    if (refresh_next.seen.size() != 0) $error("END: a command came at the end of the work");
  endtask

  task automatic stop();
    put(12'h004, 32'h0);
    end_of_work();
    if (irq !== irq_on) $error("IRQ: irq is %b after the end of the work", irq);
    expect_value("STATUS", 12'h008, 32'h0);
    expect_value("INT_STATUS", 12'h040, 32'h4, 32'h4);
    put(12'h040, 32'h4);
    expect_value("STAT_RD", 12'h050, 32'(reads));
    expect_value("STAT_WR", 12'h054, 32'(writes_sent));
    expect_value("STAT_ACT", 12'h058, 32'(activates));
    expect_value("STAT_REF", 12'h05C, 32'(refreshes));
    own = 1'b0;
  endtask

  // The bursts ------------------------------------------------------------------------------------

  typedef struct packed {logic [31:0] addr; logic [7:0] len; logic [3:0] id; logic [2:0] size; logic [1:0] burst; logic [1:0] resp; int number;} burst_t;
  burst_t ar_todo[$], aw_todo[$], w_bursts[$], r_open[16][$], b_open[16][$];
  int     ar_at [int], aw_at [int], w_end [int], done_reads = 0, done_writes = 0, r_beat [16];
  int     w_beat = 0;
  burst_t w_todo[$];
  int     full_length [4] = '{default: 0};   // bursts of 256 beats that are done, by direction and by the half of the first line
  bit     full_strobes = 1'b0, fast = 1'b0;

  bit [23:0] block_at [];             // the blocks of 256 bytes that the bursts go to
  int        blocks [bit [23:0]];

  function automatic logic [1:0] response(logic [31:0] addr, logic [2:0] size, logic [1:0] burst);
    if (longint'(addr) >= (longint'(256) << (20 + rows))) return 2'd3;
    return size != 3'd3 || burst != 2'd1 ? 2'd2 : 2'd0;
  endfunction

  function automatic burst_t some_burst(int number);
    burst_t b;
    // A burst stays inside its block of 256 bytes. A longer one goes on through the blocks of its 4 KiB, which the bench
    // knows too (see the run).
    automatic int        first = between(0, 31), room, beats;
    automatic bit [23:0] at = block_at[between(0, block_at.size() - 1)];
    room     = longest > 32 ? 512 - 32 * 32'(at[3:0]) - first : 32 - first;
    beats    = between(1, longest < room ? longest : room);
    b.addr   = {at, 5'(first), chance(80) ? 3'd0 : 3'(between(0, 7))};
    b.len    = 8'(beats - 1);
    b.id     = 4'(between(0, chance(50) ? 1 : 15));
    b.size   = 3'd3;
    b.burst  = 2'd1;
    b.number = number;
    if (chance(refused)) case (between(0, 2))
      0: b.burst = chance(50) ? 2'd0 : 2'd2;
      1: b.size  = 3'(between(0, 2));
      2: b.addr |= 32'(between(1, (16 >> rows) - 1)) << (28 + rows);
    endcase
    b.resp   = response(b.addr, b.size, b.burst);
    if (b.burst == 2'd2) begin                               // a legal WRAP
      b.len       = 8'((2 << between(0, 3)) - 1);
      b.addr[2:0] = 3'd0;
    end
    if (b.burst == 2'd0) b.len = b.len & 8'd15;              // a FIXED burst has at most 16 beats
    return b;
  endfunction

  // The bytes that a beat may write, by the rules of AXI for its size and its type. A WRAP is aligned here.
  function automatic logic [7:0] lanes(burst_t b, int beat);
    int bytes = 1 << b.size, first = 32'(b.addr[2:0]);
    int low = first - first % bytes;                         // of the first beat, down to its size
    if (b.burst != 2'd0 && beat != 0) begin low = (low + beat * bytes) % 8; first = low; end
    return 8'((32'd1 << (low + bytes)) - 1) & 8'(8'hff << first);
  endfunction

  // The last request of the bursts of each direction that have ended before this cycle. An address in the cycle of the end
  // is not later than the end.
  int last_of [2][int];                             // the last request of a burst, by direction and burst
  int ended [2] = '{-1, -1}, ended_before [2] = '{-1, -1}, ended_at [2] = '{-1, -1};
  function automatic void ends(bit write, int number);
    if (ended_at[write] != cycle) ended_before[write] = ended[write];
    ended_at[write] = cycle;
    if (last_of[write].exists(number) && last_of[write][number] > ended[write]) ended[write] = last_of[write][number];
    last_of[write].delete(number);
  endfunction

  function automatic void owe(burst_t b, bit write);
    int lines;
    int first = orders, earlier = ended_at[!write] == cycle ? ended_before[!write] : ended[!write];
    if (b.resp != 0) return;
    lines = (int'(b.addr[3]) + int'(b.len) + 2) / 2;
    for (int n = 0; n < lines; n++) begin
      bit [25:0] line = b.addr[29:4] + 26'(n);
      line_up[write].push_back('{orders, 0});
      if (write) begin
        order_w[{line, count_of(asked_w, line)}] = orders;
        write_of[{line, count_of(asked_w, line)}] = '0;
        asked_w[line] = count_of(asked_w, line) + 1;
        bare++;
      end else begin
        read_of[{line, count_of(asked_r, line)}] = '{b.number, n, orders};
        asked_r[line] = count_of(asked_r, line) + 1;
        waits.came++;
      end
      orders++;
      owed++;
    end
    last_of[write][b.number] = orders - 1;
    if (earlier >= 0) stands_before(write, earlier, first);
  endfunction

  // The error log, as section 6.3 describes it
  bit          log_valid = 1'b0, log_overflow = 1'b0;
  logic [31:0] log_info = '0, log_addr = '0;
  function automatic void log_error(burst_t b, bit write);
    if (b.resp == 0) return;
    if (log_valid) log_overflow = 1'b1;
    else begin
      log_info = {16'd0, b.id, 2'd0, b.resp, 3'd0, write, 4'd0};
      log_addr = b.addr;
    end
    log_valid = 1'b1;
  endfunction

  // Addresses and write data. In a fast run every channel offers the next thing at once.
  always @(posedge clk) if (rst_n) begin
    checks++;
    if (wready && w_bursts.size() == 0 && !(awvalid && awready)) $error("WREADY: 1 without an address for the next beat");
    if (arvalid && arready) begin
      automatic burst_t b = ar_todo.pop_front();
      ar_at[b.number] = cycle;
      r_open[b.id].push_back(b);
      owe(b, 1'b0);
      log_error(b, 1'b0);
      outstanding_reads++;
    end
    if (awvalid && awready) begin
      automatic burst_t b = aw_todo.pop_front();
      aw_at[b.number] = cycle;
      w_bursts.push_back(b);
      b_open[b.id].push_back(b);
      owe(b, 1'b1);
      log_error(b, 1'b1);
      outstanding_writes++;
    end
    if (wvalid && wready) take_data();
    if (!wvalid || wready) offer_data();
    checks++;
    if (outstanding_reads > 8 || outstanding_writes > 8) $error("OUTSTANDING: %0d reads and %0d writes", outstanding_reads, outstanding_writes);
    if (!arvalid || arready) begin
      arvalid <= #1 ar_todo.size() != 0 && (fast || chance(address_rate));
      if (ar_todo.size() != 0) {araddr, arlen, arid, arsize, arburst} <= #1 {ar_todo[0].addr, ar_todo[0].len, ar_todo[0].id, ar_todo[0].size, ar_todo[0].burst};
    end
    if (!awvalid || awready) begin
      awvalid <= #1 aw_todo.size() != 0 && (fast || chance(address_rate));
      if (aw_todo.size() != 0) {awaddr, awlen, awid, awsize, awburst} <= #1 {aw_todo[0].addr, aw_todo[0].len, aw_todo[0].id, aw_todo[0].size, aw_todo[0].burst};
    end
  end

  // The data may come before its address
  logic [63:0] next_data;
  logic [7:0]  next_strb;
  task automatic take_data();
    burst_t    b = w_todo[0];
    int        half = int'(b.addr[3]) + w_beat;               // counted from the start of the first line
    bit [25:0] line = b.addr[29:4] + 26'(half / 2);
    checks++;
    if ((wstrb & ~lanes(b, w_beat)) != 0) $error("BENCH: the strobes %b in the beat %0d of a burst with the size %0d", wstrb, w_beat, b.size);
    if (b.resp == 0) begin
      bit [57:0] key = {line, count_of(filled_w, line)};
      if (!write_of.exists(key)) $error("BENCH: no request for the data of the line %h", {line, 4'h0});
      write_of[key].data[64*(half % 2) +: 64] = wdata;
      write_of[key].strb[8*(half % 2) +: 8]   = wstrb;
      if (half % 2 == 1 || wlast) begin filled_w[line] = count_of(filled_w, line) + 1; bare--; waits.came++; end
    end
    if (wlast) begin
      w_end[b.number] = cycle;
      void'(w_todo.pop_front());
      void'(w_bursts.pop_front());
      w_beat = 0;
    end else w_beat++;
  endtask

  task automatic offer_data();
    if (w_todo.size() == 0 || !(fast || chance(data_rate))) wvalid <= #1 1'b0;
    else begin
      for (int k = 0; k < 8; k++) next_strb[k] = full_strobes || chance(70);
      if (!full_strobes && chance(10)) next_strb = 8'h00;
      next_strb &= lanes(w_todo[0], w_beat);
      next_data = {$urandom, $urandom};
      wvalid <= #1 1'b1;
      wdata  <= #1 next_data;
      wstrb  <= #1 next_strb;
      wlast  <= #1 w_beat == 32'(w_todo[0].len);
    end
  endtask

  // An offer stays as it is until the handshake
  ap_ar: assert property (@(posedge clk) rst_n && arvalid && !arready |=> arvalid && $stable({araddr, arlen, arid, arsize, arburst}));
  ap_aw: assert property (@(posedge clk) rst_n && awvalid && !awready |=> awvalid && $stable({awaddr, awlen, awid, awsize, awburst}));
  ap_w: assert property (@(posedge clk) rst_n && wvalid && !wready |=> wvalid && $stable({wdata, wstrb, wlast}));

  // Responses and read data
  int first_beat_at [int], last_end = 0;
  bit b_waits = 1'b0;
  always @(posedge clk) if (rst_n) begin
    rready <= #1 fast || chance(ready);
    bready <= #1 fast || chance(ready);
    // The first cycle of a response: the data of its burst was complete in an earlier one
    if (bvalid && !b_waits) begin
      checks++;
      if (b_open[bid].size() == 0 || !w_end.exists(b_open[bid][0].number) || w_end[b_open[bid][0].number] >= cycle)
        $error("B: a response with the ID %0d before the last beat of its burst", bid);
    end
    b_waits = bvalid && !bready;
    if (bvalid && bready) begin
      checks++;
      if (b_open[bid].size() == 0) $error("B: a response with the ID %0d that nobody waits for", bid);
      else begin
        automatic burst_t b = b_open[bid].pop_front();
        if (bresp !== b.resp) $error("BRESP: %0d for the address %h, expected %0d", bresp, b.addr, b.resp);
        ends(1'b1, b.number);
        w_end.delete(b.number);
        if (b.resp == 0 && b.len == 8'd255) full_length[{1'b1, b.addr[3]}]++;
        done_writes++;
        outstanding_writes--;
        last_end = cycle;
      end
    end
    if (rvalid && rready) begin
      checks++;
      if (r_open[rid].size() == 0) $error("R: a beat with the ID %0d that nobody waits for", rid);
      else begin
        automatic burst_t b = r_open[rid][0];
        automatic logic [31:0] at = {b.addr[31:3], 3'd0} + 32'(8 * r_beat[rid]);
        if (r_beat[rid] == 0) first_beat_at[b.number] = cycle;
        if (rresp !== b.resp) $error("RRESP: %0d for the address %h, expected %0d", rresp, b.addr, b.resp);
        if (rlast !== (r_beat[rid] == 32'(b.len))) $error("RLAST: %b in the beat %0d of %0d", rlast, r_beat[rid], b.len + 1);
        if (b.resp != 0 && rdata !== 64'd0) $error("RDATA: %h in a refused burst", rdata);
        if (b.resp == 0) begin
          automatic int half = int'(b.addr[3]) + r_beat[rid];
          automatic bit [63:0] key = {b.number, half / 2};
          checks++;
          if (!found.exists(key)) $error("DATA: the beat %0d from %h comes before its READ", r_beat[rid], at);
          else if (rdata !== found[key][64*(half % 2) +: 64]) $error("DATA: %h at %h, expected %h", rdata, at, found[key][64*(half % 2) +: 64]);
          if (half % 2 == 1 || rlast) found.delete(key);
        end
        r_beat[rid]++;
        if (rlast) begin
          void'(r_open[rid].pop_front());
          ends(1'b0, b.number);
          if (b.resp == 0 && b.len == 8'd255) full_length[{1'b0, b.addr[3]}]++;
          r_beat[rid] = 0;
          done_reads++;
          outstanding_reads--;
          last_end = cycle;
        end
      end
    end
  end

  task automatic until_done(int want_reads, int want_writes);
    int patience = 0;
    while ((done_reads < want_reads || done_writes < want_writes) && patience < 30000) begin
      @(posedge clk);
      patience++;
    end
    if (patience == 30000) $fatal(1, "STUCK: %0d of %0d reads and %0d of %0d writes are done", done_reads, want_reads, done_writes, want_writes);
  endtask

  function automatic void add(bit write, logic [31:0] addr, int beats, int id, int number);
    burst_t b;
    b = '{addr: addr, len: 8'(beats - 1), id: 4'(id), size: 3'd3, burst: 2'd1, resp: 2'd0, number: number};
    if (write) begin aw_todo.push_back(b); w_todo.push_back(b); end
    else ar_todo.push_back(b);
  endfunction

  // The measures of section 7.2 -------------------------------------------------------------------

  // Section 7.2 has limits for the reset values alone, and these are the ones of DDR4-1600. A run with +PERF has to keep
  // the conditions of section 7.1, whatever else the command line changes. Only +SPEED=2400 is measured without limits.
  bit limited;
  function automatic void measure(string name, int value, int limit);
    checks++;
    $display("%s %s %0d %0d", limited ? "PERF" : "PERF_WITHOUT_LIMIT", name, value, limit);
    if (limited && value > limit) $error("PERF %s: %0d cycles, at most %0d", name, value, limit);
  endfunction

  // Section 7.1: the registers have their reset values, as section 4.2 names them, and the measure ends inside the first
  // interval. The values here come from the specification and not from the settings of this bench.
  task automatic conditions();
    if (limited) begin
      expect_value("REFRESH", 12'h01C, {13'd0, 3'd7, 3'd0, 13'd1560});
      expect_value("TIM0", 12'h020, {4'd0, 4'd6, 2'd0, 6'd28, 3'd0, 5'd11, 3'd0, 5'd11});
      expect_value("TIM1", 12'h024, {6'd0, 10'd280, 3'd0, 5'd12, 1'd0, 7'd39});
      expect_value("TIM2", 12'h028, {12'd0, 4'd5, 2'd0, 6'd28, 4'd6, 4'd5});
      expect_value("TIM3", 12'h02C, {19'd0, 5'd8, 4'd6, 4'd2});
      expect_value("LAT", 12'h030, {19'd0, 5'd9, 3'd0, 5'd11});
    end
    expect_value("SCHED", 12'h014, 32'd16);
    expect_value("MAP", 12'h018, 32'h21);
    expect_value("INT_ENABLE", 12'h044, 32'd0);
    checks++;
    if (QDEPTH != 8) $error("PERF: QDEPTH is %0d", QDEPTH);
  endtask

  // The PHY returns each line in the second cycle after the one with its last slot. Counted from the signals alone.
  int  read_slots = 0, lines_back = 0, last_slot_of [$];
  bit  fixed_return = 1'b0;
  always @(posedge clk) if (rst_n && fixed_return) begin
    if (phy_rddata_valid) begin
      checks++;
      lines_back++;
      if (last_slot_of.size() == 0 || cycle - last_slot_of[0] != 2) $error("PERF: a line comes %0d cycles after its last slot, and not 2", last_slot_of.size() == 0 ? -1 : cycle - last_slot_of[0]);
      if (last_slot_of.size() != 0) void'(last_slot_of.pop_front());
    end
    for (int p = 0; p < 4; p++) if (phy_rddata_en[p]) begin
      read_slots++;
      if (read_slots % 4 == 0) last_slot_of.push_back(cycle);
    end
  end
  function automatic void inside_interval();
    checks++;
    if (limited && intervals != 0) $error("PERF: the first interval ended during the measure");
  endfunction

  task automatic performance();
    int worst;
    fast = 1'b1; full_strobes = 1'b1; fixed_return = 1'b1; limited = option("SPEED", 1600) == 1600;
    conditions();
    add(1'b0, 32'h0, 2, 0, 0);
    until_done(1, 0);
    inside_interval();
    measure("one_read", first_beat_at[0] - ar_at[0], 20);
    stop(); enable();   // closes the banks and begins a new interval
    for (int n = 0; n < 64; n++) add(1'b0, 32'(128 * n), 16, n % 8, 100 + n);
    until_done(65, 0);
    inside_interval();
    measure("reads_in_order", last_end - ar_at[100], 1120);
    stop(); enable();
    for (int n = 0; n < 64; n++) add(1'b1, 32'(128 * n), 16, n % 8, 200 + n);
    until_done(65, 64);
    inside_interval();
    measure("writes_in_order", last_end - aw_at[200], 1120);
    stop(); enable();
    for (int n = 0; n < 48; n++) begin
      add(1'b0, 32'(128 * n), 16, n % 8, 300 + n);
      add(1'b1, 32'h102000 + 32'(128 * n), 16, n % 8, 400 + n);
    end
    until_done(113, 112);
    inside_interval();
    measure("both_directions", last_end - (ar_at[300] < aw_at[400] ? ar_at[300] : aw_at[400]), 1280);
    stop(); enable();
    for (int n = 0; n < 256; n++) add(1'b0, {2'd0, 26'($urandom), 4'd0}, 2, n % 8, 1000 + n);
    until_done(369, 112);
    inside_interval();
    measure("random_reads", last_end - ar_at[1000], 900);
    stop();
    postpone = 0;
    put(12'h01C, {13'd0, 3'd0, 3'd0, 13'(trefi)});
    if (limited) expect_value("REFRESH", 12'h01C, {13'd0, 3'd0, 3'd0, 13'd1560});   // what section 7.2 names for this measure
    enable();
    for (int n = 0; n < 3500; n++) add(1'b0, {2'd0, 26'($urandom), 4'd0}, 2, n % 8, 2000 + n);
    while (intervals < 4) @(posedge clk);
    repeat (400) @(posedge clk);
    ar_todo = ar_todo[0:0];
    while (outstanding_reads != 0 || arvalid) @(posedge clk);
    worst = 0;
    foreach (first_beat_at[n]) if (n >= 2000 && first_beat_at[n] - ar_at[n] > worst) worst = first_beat_at[n] - ar_at[n];
    measure("longest_latency", worst, 250);
    checks++;
    if (lines_back != reads) $error("PERF: %0d lines for %0d READ commands", lines_back, reads);
  endtask

  // A disable right after a few writes, an enable as soon as BUSY is 0, and reads that wait for it. The distances of section
  // 5.7 hold over both. The last ACTIVATE before and the fourth one after can stand as close as TFAW allows.
  // In one round of three, software changes a timing register in between, up or down. The commands before keep the old limits.
  int over_enable = 1000;        // the least distance of such two ACTIVATE commands
  function automatic int either(int low, int high);
    return chance(30) ? low : chance(40) ? high : between(low, high);
  endfunction
  task automatic other_timing(int which);
    case (which)
      0: begin trcd = either(4, 31); trp = either(4, 31); tras = either(16, 63); trtp = either(4, 15); put_tim0(); end
      1: begin trc = either(20, 127); twr = either(8, 31); trfc = either(64, 300); put_tim1(); end
      2: begin trrd_s = either(4, 15); trrd_l = either(4, 15); tfaw = either(16, 63); tccd_l = either(4, 15); put_tim2(); end
      default: begin trtw = either(8, 31); twtr_s = either(1, 15); twtr_l = either(1, 15); put_tim3(); end
    endcase
  endtask
  // The end of the work leaves the duty to refresh after a PRECHARGE as it is, and so does a command of software (Q-38). The block
  // sends no such PRECHARGE without a debt, so the bench makes one up. The next command of the block is the REFRESH, or an ACTIVATE,
  // which has to give the report.
  task automatic duty_over_disable();
    int number = 0;
    for (int between_them = 0; between_them < 3; between_them++) for (int activate = 0; activate < 2; activate++) begin
      repeat (trfc / 4 + 4) @(posedge clk);
      #1 is_open[0] = 1'b1; used[0] = 1'b1;
      command(4 * longint'(cycle), 3'd0, 1'b1, 17'h08000);
      @(negedge clk) #1 duty(1'b1, "after the PRECHARGE");
      put(12'h004, 32'h0);
      end_of_work();
      duty(1'b1, "after the end of the work");
      own = 1'b0;
      case (between_them)
        1: put(12'h010, {12'(trfc / 4), 1'b0, 2'd1, 17'd0});              // a REFRESH of software
        2: put(12'h010, {12'd2, 1'b0, 2'd0, 1'b0, 2'd3, 14'h0000});       // MRS to MR3
        default: ;
      endcase
      until_idle();
      repeat (200) @(posedge clk);
      duty(1'b1, "after software");
      first_wanted = 1'b1; act_wanted = 1'(activate);
      enable();
      if (activate != 0) begin
        add(1'b0, {2'd0, line_of(3'd0, 16'h0012, 7'd3), 4'd0}, 2, 0, number++);
        until_done(number, 0);
      end else for (int n = 0; n < 32'(trefi) + 100 && own_refreshes == 0; n++) @(posedge clk);
      @(negedge clk) #1;
      checks++;
      if (first_wanted || first_came) $error("DUTY: the block sent no command, case %0d", between_them);
      first_wanted = 1'b0;
    end
    stop();
  endtask
  task automatic duty(bit wanted, string when_);
    checks++;
    if (refresh_next.due !== wanted) $error("DUTY: %b, expected %b, %s", refresh_next.due, wanted, when_);
  endtask

  task automatic again(int rounds);
    int     number = 0, reads_then = 0, writes_then = 0, activates_then, usual [14];
    longint last_act;
    fast = 1'b1; delay = 1;
    usual = '{trcd, trp, tras, trtp, trc, twr, trfc, trrd_s, trrd_l, tfaw, tccd_l, trtw, twtr_s, twtr_l};
    for (int round = 0; round < rounds; round++) begin
      bit changed = round % 3 == 2;
      // One request for each bank, so that each one needs an ACTIVATE. The writes come one in each cycle, and TRRD_L moves the
      // ACTIVATE commands to other phases.
      int count = between(1, 6);
      for (int n = 0; n < count; n++) add(1'b1, {2'd0, line_of(3'(n + round), 16'($urandom) & 16'h3fff, 7'($urandom)), 4'd0}, 1, n, number++);
      writes_then += count;
      while (aw_todo.size() != 0) @(posedge clk);
      put(12'h004, 32'h0);
      for (int n = 0; n < 4; n++) add(1'b0, {2'd0, line_of({n[0], 2'(n / 2 + round)}, 16'($urandom) & 16'h3fff, 7'($urandom)), 4'd0}, 2, n, number++);
      repeat (between(0, 1)) @(posedge clk);
      if (changed) begin until_idle(); other_timing(round / 3 % 4); end
      enable_soon();
      last_act       = last_acts[0];
      activates_then = activates;
      reads_then += 4;
      until_done(reads_then, writes_then);
      checks++;
      if (activates != activates_then + 4) $error("AGAIN: %0d ACTIVATE commands for 4 reads of closed banks", activates - activates_then);
      if (!changed && last_acts[0] - last_act < over_enable) over_enable = 32'(last_acts[0] - last_act);
      put(12'h004, 32'h0);
      end_of_work();
      if (changed) begin
        trcd = usual[0]; trp = usual[1]; tras = usual[2]; trtp = usual[3]; trc = usual[4]; twr = usual[5]; trfc = usual[6];
        trrd_s = usual[7]; trrd_l = usual[8]; tfaw = usual[9]; tccd_l = usual[10]; trtw = usual[11]; twtr_s = usual[12]; twtr_l = usual[13];
        case (round / 3 % 4)
          0: put_tim0();
          1: put_tim1();
          2: put_tim2();
          default: put_tim3();
        endcase
      end
      enable();
    end
    stop();
    checks++;
    if (over_enable != tfaw) $error("COVER: the least distance over an enable is %0d slots, and TFAW is %0d", over_enable, tfaw);
    $display("AGAIN %0d", over_enable);
  endtask

  // Intervals that are shorter than a REFRESH takes. The debt grows to 9, and the block reports it (section 5.8). After
  // the end of the work the debt is 0, and refreshes are missing. So this part looks at the registers alone.
  task automatic overload();
    int before_it = refreshes, patience = 0;
    lossy = 1'b1;
    own = 1'b1;
    is_open = '0;
    put(12'h01C, {13'd0, 3'd0, 3'd0, 13'd64});
    trfc = 1023;
    put_tim1();
    put(12'h044, 32'h2);
    expect_value("INT_STATUS before the overload", 12'h040, 32'h0, 32'h2);
    put(12'h004, 32'h1);
    while (irq !== 1'b1 && patience < 5000) begin @(posedge clk); patience++; end
    expect_value("REF_LATE", 12'h040, 32'h2, 32'h2);
    repeat (300) @(posedge clk);
    expect_value("REF_DEBT", 12'h008, 32'(9 << 4), 32'hF0);
    put(12'h004, 32'h0);
    until_idle();
    expect_value("STATUS after the overload", 12'h008, 32'h0);
    checks++;
    if (refreshes - before_it < 9) $error("OVERLOAD: only %0d REFRESH commands", refreshes - before_it);
    own = 1'b0;
  endtask

  // The run ---------------------------------------------------------------------------------------

  initial begin
    automatic int number = 0, wanted_reads = 0, wanted_writes = 0;
    choose();
    if ($test$plusargs("PERF")) begin map_mode = 1; rows = 2; max_pass = 16; postpone = 7; delay = -2; irq_on = 1'b0; end
    repeat (3) @(posedge clk);
    #1 rst_n = 1'b1;
    start();
    if ($test$plusargs("PERF")) performance();
    else if (option("AGAIN", 0) != 0) again(option("AGAIN", 0));
    else if (option("DUTY", 0) != 0) duty_over_disable();
    else begin
      // Half of the blocks share rows and banks, so that requests meet. For long bursts, 16 blocks make up 4 KiB.
      block_at = new[spread];
      for (int n = 0; n < spread; n++) begin
        bit [23:0] at;
        do at = 24'($urandom) & (24'h0fffff << rows) & 24'h3fffff & ((24'd1 << (20 + rows)) - 24'd1); while (blocks.exists(at));
        if (n % 2 == 1 && !blocks.exists({block_at[n-1][23:3], block_at[n-1][2:0] ^ 3'd1})) at = block_at[n-1] ^ 24'd1;
        if (longest > 32) at = n % 16 == 0 ? at & ~24'd15 : block_at[n-1] + 24'd1;
        block_at[n] = at;
        blocks[at] = n;
      end
      if (longest == 256) for (int n = 0; n < 4; n++) begin   // the longest bursts, from both halves of a line
        automatic burst_t b = '{addr: {block_at[16 * between(0, spread / 16 - 1)], 4'd0, n[0], 3'd0}, len: 8'd255, id: 4'(n), size: 3'd3, burst: 2'd1, resp: 2'd0, number: number++};
        if (n[1]) begin aw_todo.push_back(b); w_todo.push_back(b); wanted_writes++; end
        else begin ar_todo.push_back(b); wanted_reads++; end
      end
      for (int round = 0; round < 3; round++) begin
        for (int n = 0; n < bursts; n++) begin
          automatic burst_t b = some_burst(number++);
          if (chance(writes)) begin aw_todo.push_back(b); w_todo.push_back(b); wanted_writes++; end
          else begin ar_todo.push_back(b); wanted_reads++; end
        end
        if (round == 1) begin  // the end of the work comes while bursts are under way
          repeat (between(20, 400)) @(posedge clk);
          put(12'h004, 32'h0);
          repeat (2) @(posedge clk);
          checks++;
          if (arready || awready) $error("DISABLE: the block still takes addresses");
          end_of_work();
          if (trfc_next != 0) begin   // at once: the last REFRESH keeps the TRFC of its time
            trfc = trfc_next;
            put_tim1();
          end else begin
            repeat (between(0, 100)) @(posedge clk);
            own = 1'b0;
            put(12'h010, {12'(trfc / 4), 1'b0, 2'd1, 17'd0});   // a REFRESH of software
            until_idle();
          end
          enable();
        end
        fork
          until_done(wanted_reads, wanted_writes);
          repeat (100) poll();
        join
      end
      expect_value("ERR_INFO", 12'h048, log_info | {30'd0, log_overflow, log_valid});
      expect_value("ERR_ADDR", 12'h04C, log_addr);
      stop();
      overload();
      checks++;
      if (option("SUMS", 0) != 0 && !(exact.exists("TWR") && exact.exists("TWTR_S") && exact.exists("TWTR_L"))) $error("COVER: not each of the longest sums was met exactly");
      checks++;
      if (data_rate < 10 && bare_refreshes == 0) $error("COVER: no REFRESH while the only requests are writes without their data");
      checks++;
      if (longest == 256) foreach (full_length[n]) if (full_length[n] == 0) $error("COVER: no burst of 256 beats of the kind %b is done", 2'(n));
    end
    $write("EXACT");
    foreach (exact[name]) $write(" %s", name);
    $display("");
    $display("DONE %0d cycles, %0d reads, %0d writes, %0d activates, %0d refreshes, %0d turns, gap %0d, passed %0d", cycle, reads, writes_sent, activates, refreshes, turns, longest_gap, most_passed);
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
