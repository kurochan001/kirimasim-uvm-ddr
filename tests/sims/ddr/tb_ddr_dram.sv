// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The model of the DRAM alone. This bench drives the pins by itself and keeps a content of its own. In every clock it compares
// DQ and DQS with what the mode registers ask for, so data that comes a clock early or late is an error, and so is a strobe
// that nobody has asked for. The limits of time are kept where the model needs them, and the long waits of the start are short:
// the model does not check them.
//
// With FAULTS at 0 every command is legal. With FAULTS at 1 each part makes a mistake: "PART" lines say which reports have to
// come until the next one, and the bench checks their number and what the model does then.
module tb;
  import ddr_pkg::*;
  parameter int TCK    = 1250;                     // the clock in ps
  parameter bit FAULTS = 1'b0;
  parameter int START  = 0;                        // s before the clock begins. The model may not depend on how late it is

  ddr4_if pins ();
  ddr_dram dram (.pins(pins));

  int checks = 0;
  function automatic void check(input bit ok, input string what);
    checks++;
    if (!ok) $error("TB: %s", what);
  endfunction

  // The pins ---------------------------------------------------------------------------------------------

  localparam int SIZE = 4096;                      // clocks that can be planned ahead
  typedef struct packed {
    logic        cs_n, act_n, bg;
    logic [1:0]  ba;
    logic [16:0] a;
    bit   [1:0]  wr;                               // write data on each half of DQ
    logic [31:0] dq;                               // both transfers, the first one in the low half
    logic [3:0]  dm_n;
  } slot_t;
  localparam slot_t DES = '{cs_n: 1'b1, act_n: 1'bx, bg: 1'bx, ba: 'x, a: 'x, wr: '0, dq: 'x, dm_n: 'x};
  slot_t       tape [SIZE];
  bit          rd_on [SIZE];                       // clocks in which the DRAM has to send data, and which
  logic [31:0] rd_data [SIZE];
  int          clock = 0;                          // the number of the last rising edge
  logic        next_reset_n = 1'bx, next_cke = 1'bx;
  int          pins_seen = 0;

  logic [15:0] dq_out;
  logic [1:0]  dq_on = '0, dqs_on = '0;
  logic        dqs_out = 1'b0;
  bit   [1:0]  gap_on = '0;                        // the pairs of strobes that have no level now, and what they have instead
  logic        gap_value = 1'bz;
  for (genvar i = 0; i < 2; i++) begin : lane
    assign pins.dq[8 * i +: 8] = dq_on[i] ? dq_out[8 * i +: 8] : 'z;
    assign pins.dqs_t[i] = gap_on[i] ? gap_value : dqs_on[i] ? dqs_out : 1'bz;
    assign pins.dqs_c[i] = gap_on[i] ? gap_value : dqs_on[i] ? !dqs_out : 1'bz;
  end

  // The time to the next edge of the clock, which is number 2 * n for the falling edge of the clock n and one less for its rising
  // edge. Before one chosen edge the strobes of gap_lanes lose their level for gap_ps
  int          gap_edge = -1, gap_ps = 1;
  bit   [1:0]  gap_lanes = '0;
  task automatic until_edge(input int number, input int ps);
    if (number != gap_edge) #(ps * 1ps);
    else begin
      #((ps - gap_ps) * 1ps) gap_on = gap_lanes;
      #(gap_ps * 1ps) gap_on = '0;                 // at the time of the edge
    end
  endtask

  // A quarter of a clock after each edge: what the DRAM sends, and Z when it sends nothing
  function automatic void look(input bit second);
    automatic int at = clock % SIZE, after = (clock + 1) % SIZE;
    if (rd_on[at]) begin
      pins_seen++;
      check(pins.dq === (second ? rd_data[at][31:16] : rd_data[at][15:0]),
            $sformatf("clock %0d: DQ is %h, and %h was expected", clock, pins.dq, second ? rd_data[at][31:16] : rd_data[at][15:0]));
      check(pins.dqs_t === {2{!second}} && pins.dqs_c === {2{second}}, $sformatf("clock %0d: DQS is %b with data", clock, pins.dqs_t));
    end else if (tape[at].wr == 0 && tape[after].wr == 0) begin
      check(pins.dq === 'z, $sformatf("clock %0d: DQ is %h without a READ", clock, pins.dq));
      check(pins.dqs_t === (rd_on[after] ? 2'b00 : 2'bzz) && pins.dqs_c === (rd_on[after] ? 2'b11 : 2'bzz),
            $sformatf("clock %0d: DQS is %b before or after the data", clock, pins.dqs_t));
    end
  endfunction

  initial begin
    automatic int quarter = TCK / 4;
    automatic slot_t s;
    foreach (tape[i]) tape[i] = DES;
    pins.odt = 1'b0;
    pins.ck_t = 1'b0;
    pins.ck_c = 1'b1;
    pins.dm_n = 2'b11;
    if (START > 0) #(START * 1s);
    #10;
    forever begin
      clock++;
      s = tape[(clock + 1) % SIZE];
      pins.ck_t = 1'b1;
      pins.ck_c = 1'b0;
      dqs_out = 1'b1;
      dqs_on = tape[clock % SIZE].wr;
      if (dqs_on == 0) begin dqs_out = 1'b0; dqs_on = s.wr; end
      #(quarter * 1ps);
      look(1'b0);
      dq_out = tape[clock % SIZE].dq[31:16];
      pins.dm_n = tape[clock % SIZE].dm_n[3:2];
      until_edge(2 * clock, TCK / 2 - quarter);
      pins.ck_t = 1'b0;
      pins.ck_c = 1'b1;
      dqs_out = 1'b0;
      {pins.cs_n, pins.act_n, pins.bg, pins.ba, pins.a} = {s.cs_n, s.act_n, s.bg, s.ba, s.a};
      pins.reset_n = next_reset_n;
      pins.cke = next_cke;
      #(quarter * 1ps);
      look(1'b1);
      dq_on = s.wr;
      dq_out = s.dq[15:0];
      pins.dm_n = s.dm_n[1:0];
      tape[clock % SIZE] = DES;
      rd_on[clock % SIZE] = 1'b0;
      until_edge(2 * clock + 1, TCK - TCK / 2 - quarter);
    end
  end

  // The commands -----------------------------------------------------------------------------------------

  int           cursor = 8;                        // the clock of the next command
  int           cl, cwl, al, length;               // the settings that the bench has sent
  bit [15:0]    row_of [8];
  logic [127:0] content [int unsigned];            // the bench's own content, by bank, row and bits 9 to 3 of the column

  // Go to the time just before the next command. The clock before it may have read its slot of the tape already, so this stops
  // one clock earlier
  task automatic catch_up();
    while (clock < cursor - 2) @(posedge pins.ck_t);
  endtask

  // Until all data has gone over the pins
  task automatic settle();
    cursor += 80;
    catch_up();
  endtask

  task automatic send(input logic act_n, input logic [2:0] bank, input logic [16:0] a, input int gap);
    tape[cursor % SIZE].cs_n = 1'b0;
    tape[cursor % SIZE].act_n = act_n;
    {tape[cursor % SIZE].bg, tape[cursor % SIZE].ba} = bank;
    tape[cursor % SIZE].a = a;
    cursor += gap;
    while (clock < cursor - SIZE / 2) @(posedge pins.ck_t);
  endtask

  task automatic mrs(input int number, input bit [13:0] value);
    send(1'b1, 3'(number), {3'd0, value}, 8);
  endtask
  task automatic zqcl();
    cursor += 16;
    send(1'b1, 3'd0, {3'd6, 14'h0400}, 32);
  endtask
  task automatic activate(input bit [2:0] bank, input bit [15:0] row);
    row_of[bank] = row;
    send(1'b0, bank, {1'b0, row}, 11);
  endtask
  task automatic precharge(input bit [2:0] bank);
    send(1'b1, bank, {3'd2, 14'h3BFF}, 11);        // every bit but A10 may have any value
  endtask
  task automatic precharge_all();
    send(1'b1, 3'($urandom), {3'd2, 14'h0400}, 11);
  endtask
  task automatic refresh();
    send(1'b1, 3'($urandom), {3'd1, 14'($urandom)}, 40);
  endtask

  function automatic int unsigned place(input bit [2:0] bank, input bit [9:0] col);
    return 32'({bank, row_of[bank], col[9:3]});
  endfunction

  function automatic logic [127:0] known(input int unsigned at);
    return content.exists(at) ? content[at] : 'x;
  endfunction

  function automatic logic [127:0] random_line();
    return {$urandom, $urandom, $urandom, $urandom};
  endfunction

  // The line comes in the clocks from CL + AL on. clocks is less than 4 for a chopped burst
  task automatic expect_line(input logic [127:0] line, input int clocks);
    for (int i = 0; i < clocks; i++) begin
      rd_on[(cursor + cl + al + i) % SIZE] = 1'b1;
      rd_data[(cursor + cl + al + i) % SIZE] = line[32 * i +: 32];
    end
  endtask

  task automatic read(input bit [2:0] bank, input bit [9:0] col, input int gap = 4, input int clocks = 4);
    expect_line(known(place(bank, col)), clocks);
    send(1'b1, bank, {3'd5, 1'b0, clocks == 4, 2'b00, col}, gap);
  endtask

  // The data on the pins. late moves it against the command
  task automatic drive_line(input logic [127:0] line, input logic [15:0] keep, input int clocks = 4, input int late = 0,
                            input bit [1:0] lanes = 2'b11);
    for (int i = 0; i < clocks; i++) begin
      tape[(cursor + cwl + al + i + late) % SIZE].wr = lanes;
      tape[(cursor + cwl + al + i + late) % SIZE].dq = line[32 * i +: 32];
      tape[(cursor + cwl + al + i + late) % SIZE].dm_n = ~keep[4 * i +: 4];
    end
  endtask

  task automatic write(input bit [2:0] bank, input bit [9:0] col, input logic [127:0] line, input bit [15:0] keep = '0, input int gap = 4,
                       input int clocks = 4);
    automatic logic [127:0] now = known(place(bank, col));
    drive_line(line, keep, clocks);
    for (int i = 0; i < 4 * clocks; i++) if (!keep[i]) now[8 * i +: 8] = line[8 * i +: 8];
    content[place(bank, col)] = now;
    send(1'b1, bank, {3'd4, 1'b0, clocks == 4, 2'b00, col}, gap);
  endtask

  // The start --------------------------------------------------------------------------------------------

  // Codes of the latencies in MR0 and MR2, by CL - 9 and by CWL. Two of each are in section 5.3 of the specification
  localparam bit [4:0] CL_CODE [16] = '{0, 1, 2, 3, 4, 5, 6, 7, 13, 8, 14, 9, 15, 10, 12, 11};
  localparam int       CWL_OF [8] = '{9, 10, 11, 12, 14, 16, 18, 20};
  localparam int       ORDER [7] = '{3, 6, 5, 4, 2, 1, 0};
  bit [13:0] mr [7];

  function automatic void settings(input int new_cl, input int cwl_code);
    automatic bit [4:0] code = CL_CODE[new_cl - 9];
    mr = '{{1'b0, code[4], 3'b001, 1'b1, 1'b0, code[3:1], 1'b0, code[0], 2'b00}, 14'h0001, 14'(cwl_code << 3), 14'h0000, 14'h0000, 14'h0400, 14'h0400};
    cl = new_cl;
    cwl = CWL_OF[cwl_code];
    al = 0;
  endfunction

  task automatic power_up();
    catch_up();
    next_reset_n = 1'b0;
    next_cke = 1'b0;
    @(negedge pins.ck_t);                          // the pins change now, and what was planned is void
    foreach (rd_on[i]) rd_on[i] = 1'b0;
    foreach (tape[i]) tape[i] = DES;
    content.delete();
    cursor += 8;
    catch_up();
    next_reset_n = 1'b1;
    cursor += 8;
    catch_up();
    next_cke = 1'b1;
    cursor += 8;
  endtask

  task automatic start();
    power_up();
    foreach (ORDER[i]) mrs(ORDER[i], mr[ORDER[i]]);
    zqcl();
  endtask

  // The legal parts --------------------------------------------------------------------------------------

  int cl_seen [25], cwl_seen [21], gap_seen [9], bank_seen [8], row_bit_seen [16], col_bit_seen [10], byte_kept [16];

  // Bursts with every distance from 4 to 8 clocks, in both directions
  task automatic bursts(input int number);
    automatic bit [2:0] bank = 3'($urandom);
    automatic int gap;
    activate(bank, 16'($urandom));
    activate(bank ^ 3'd4, 16'($urandom));
    for (int i = 0; i < number; i++) begin
      gap = $urandom_range(8, 4);
      gap_seen[gap]++;
      write({bank[2] ^ i[0], bank[1:0]}, {6'($urandom_range(2)), 1'($urandom), 3'd0}, random_line(), $urandom_range(2) == 0 ? 16'($urandom) : '0, gap);
    end
    cursor += cwl + al + 1;                        // the first READ that may see the data of the last WRITE
    for (int i = 0; i < number; i++) begin
      gap = $urandom_range(8, 4);
      gap_seen[gap]++;
      read({bank[2] ^ i[0], bank[1:0]}, {6'($urandom_range(2)), 1'($urandom), 3'd0}, gap);
    end
    cursor += cl + al;
    precharge(bank);
    precharge(bank ^ 3'd4);
  endtask

  // Each byte of a line has a place of its own, and the back door shows and changes the same content
  task automatic places();
    automatic logic [127:0] line = random_line();
    automatic bit [2:0] bank;
    automatic bit [15:0] row;
    automatic bit [9:0] col;
    for (int n = 0; n < 16; n++) begin
      for (int i = 0; i < 16; i++) line[8 * i +: 8] = 8'(16 * n + i);
      bank = 3'(n);
      row = 16'($urandom);
      col = 10'($urandom) & 10'h3F8;
      activate(bank, row);
      write(bank, col, line);
      settle();
      for (int i = 0; i < 8; i++) begin
        check(dram.read_byte(bank[2], bank[1:0], row, col + 10'(i), 1'b0) === 8'(16 * n + 2 * i), "the low half of a column");
        check(dram.read_byte(bank[2], bank[1:0], row, col + 10'(i), 1'b1) === 8'(16 * n + 2 * i + 1), "the high half of a column");
      end
      check(dram.read_line(bank[2], bank[1:0], row, col) === line, "a line through the back door");
      check(dram.read_line(bank[2], bank[1:0], ~row, col) === 'x && dram.read_byte(bank[2], bank[1:0], ~row, col, 1'b0) === 'x,
            "a page that nobody has written");
      line = random_line();
      dram.write_line(bank[2], bank[1:0], row, col ^ 10'h008, line);
      content[place(bank, col ^ 10'h008)] = line;
      dram.write_byte(bank[2], bank[1:0], row, col ^ 10'h015, 1'b1, 8'h5A);     // column 5 of another line, high half
      content[place(bank, col ^ 10'h010)] = {32'hx, 8'h5A, 88'hx};
      read(bank, col);
      read(bank, col ^ 10'h008);
      read(bank, col ^ 10'h010);
      settle();
      precharge_all();
    end
  endtask

  // Lines whose places differ in one bit are different lines
  task automatic address_bits();
    automatic bit [15:0] row = 16'($urandom);
    automatic bit [9:0] col = 10'($urandom) & 10'h3F8;
    for (int bank = 0; bank < 8; bank++) begin
      bank_seen[bank]++;
      for (int i = -1; i < 16; i++) begin
        activate(3'(bank), i < 0 ? row : row ^ 16'(1 << i));
        write(3'(bank), col, random_line(), '0, 40);
        precharge(3'(bank));
        if (i >= 0) row_bit_seen[i]++;
      end
      activate(3'(bank), row);
      for (int i = 3; i < 10; i++) begin
        write(3'(bank), col ^ 10'(1 << i), random_line());
        col_bit_seen[i]++;
      end
      cursor += 40;
      precharge(3'(bank));
    end
    for (int bank = 0; bank < 8; bank++) begin
      for (int i = -1; i < 16; i++) begin
        activate(3'(bank), i < 0 ? row : row ^ 16'(1 << i));
        read(3'(bank), col, 12);
        precharge(3'(bank));
      end
      activate(3'(bank), row);
      for (int i = 3; i < 10; i++) read(3'(bank), col ^ 10'(1 << i));
      cursor += 8;
      precharge(3'(bank));
    end
  endtask

  // Each byte kept alone, each byte written alone, and random masks
  task automatic masks();
    automatic bit [15:0] keep;
    activate(3'd5, 16'h1234);
    write(3'd5, 10'h100, random_line());
    for (int i = 0; i < 100; i++) begin
      keep = i < 16 ? 16'(1 << i) : i < 32 ? ~16'(1 << (i - 16)) : i == 32 ? '1 : 16'($urandom);
      for (int b = 0; b < 16; b++) byte_kept[b] += int'(keep[b]);
      write(3'd5, 10'h100, random_line(), keep, cwl + 4 + 1);
      read(3'd5, 10'h100, cl + 4);
    end
    // A line that keeps all bytes does not come into being
    write(3'd5, 10'h200, random_line(), '1, cwl + 4 + 1);
    read(3'd5, 10'h200, cl + 4);
    precharge(3'd5);
  endtask

  // The settings that the controller does not use, but the model has
  task automatic other_modes();
    settings(11, 0);
    mr[0][1:0] = 2'd2;                             // bursts of 4, whatever A12 is
    start();
    activate(3'd2, 16'd7);
    write(3'd2, 10'h010, random_line(), '0, 40, 2);
    read(3'd2, 10'h010, 40, 2);
    precharge(3'd2);
    mr[0][1:0] = 2'd1;                             // A12 chooses
    start();
    activate(3'd2, 16'd7);
    write(3'd2, 10'h010, random_line(), '0, 40, 4);
    write(3'd2, 10'h010, random_line(), '0, 40, 2);
    read(3'd2, 10'h010, 40, 2);
    read(3'd2, 10'h010, 40, 4);
    precharge(3'd2);
    settings(11, 3);
    for (int code = 1; code <= 2; code++) begin    // an additive latency of CL - 1 and CL - 2
      mr[1][4:3] = 2'(code);
      al = 11 - code;
      start();
      bursts(6);
    end
    settings(11, 0);
    mr[5] = 14'h0000;                              // without the mask DM_n means nothing
    start();
    activate(3'd2, 16'd7);
    drive_line(128'h0F0E0D0C0B0A09080706050403020100, 16'hFFFF);
    content[place(3'd2, 10'h010)] = 128'h0F0E0D0C0B0A09080706050403020100;
    send(1'b1, 3'd2, {3'd4, 14'h1010}, 40);
    read(3'd2, 10'h010, 40);
    precharge(3'd2);
    settings(11, 0);
    mr[1][12] = 1'b1;                              // the outputs off: DQS stays at Z
    start();
    activate(3'd2, 16'd7);
    send(1'b1, 3'd2, {3'd5, 14'h1010}, 40);
    precharge(3'd2);
  endtask

  // Before ZQCL a register may be written again. The first writes keep the order, and the last value of each register holds
  task automatic written_again();
    automatic bit [13:0] last [7];
    for (int n = 0; n < 24; n++) begin
      settings(9 + n % 16, (n * 3) % 8);
      last = mr;
      settings(24 - n % 16, (n * 3 + 1 + n % 7) % 8);              // other latencies come first
      mr[1][4:3] = 2'(n % 3);
      mr[5] = 14'h0000;
      mr[6] = 14'h0800;
      if (n % 2 == 0) mr[0][8] = 1'b0;                             // one of the two writes to MR0 resets the DLL
      else last[0][8] = 1'b0;
      power_up();
      foreach (ORDER[i]) begin
        mrs(ORDER[i], mr[ORDER[i]]);
        if (n % 4 == 3) mrs(ORDER[i], last[ORDER[i]]);             // at once, or after the first write of all
      end
      if (n % 4 != 3) for (int i = 0; i < 7; i++) mrs((i + n) % 7, last[(i + n) % 7]);
      settings(9 + n % 16, (n * 3) % 8);
      zqcl();
      bursts(8);
      settle();
      check(dram.cl == cl && dram.cwl == cwl && dram.al == 0 && dram.dm_on && dram.tccd_l == 5 && dram.mode[0] === last[0],
            "the last value of a mode register does not hold");
      check(dram.seen[MRS] == 14, "the writes to the mode registers");
    end
  endtask

  // RESET_n in the middle of bursts: the pins are free at once, the content and the settings are gone
  task automatic resets();
    for (int after = 0; after < 20; after++) begin
      settings(11, 0);
      start();
      activate(3'd1, 16'd3);
      write(3'd1, 10'h008, random_line(), '0, 14);
      read(3'd1, 10'h008);
      read(3'd1, 10'h008);
      cursor += after;                             // from before the data to after it
      power_up();                                  // no data is expected from here on
      check(dram.read_line(1'b0, 2'd1, 16'd3, 10'h008) === 'x, "RESET_n leaves the content");
      check(!dram.busy() && dram.open == 0 && dram.mode_set == 0, "RESET_n leaves a state");
      foreach (ORDER[i]) mrs(ORDER[i], mr[ORDER[i]]);
      zqcl();
      activate(3'd1, 16'd3);
      read(3'd1, 10'h008, 40);
      precharge_all();
    end
  endtask

  task automatic legal();
    for (int c = 9; c <= 24; c++) for (int w = 0; w < 8; w++) begin
      settings(c, w);
      start();
      cl_seen[cl]++;
      cwl_seen[cwl]++;
      bursts(8);
      refresh();
      settle();
      check(dram.cl == c && dram.cwl == CWL_OF[w] && dram.al == 0 && dram.dm_on && dram.burst == 8, "the settings that the model shows");
      check(dram.wr == 12 && dram.tccd_l == 5, "the write recovery and the distance that the model shows");
      check(dram.seen[MRS] == 7 && dram.seen[ZQCL] == 1 && dram.seen[ACTIVATE] == 2 && dram.seen[READ] == 8 && dram.seen[WRITE] == 8 && dram.seen[REFRESH] == 1,
            "the commands that the model has counted");
    end
    settings(11, 0);
    start();
    places();
    address_bits();
    masks();
    settle();
    // The values of section 5.3 for the faster device
    settings(17, 3);
    mr = '{14'h0964, 14'h0001, 14'h0018, 14'h0000, 14'h0000, 14'h0400, 14'h0800};
    start();
    bursts(20);
    settle();
    check(dram.cl == 17 && dram.cwl == 12 && dram.wr == 18 && dram.tccd_l == 6, "the settings for DDR4-2400");
    other_modes();
    written_again();
    resets();
    settle();
    check(dram.reports == 0, "a report without a mistake");
    for (int i = 9; i <= 24; i++) check(cl_seen[i] > 0, $sformatf("cover: no CL %0d", i));
    foreach (CWL_OF[i]) check(cwl_seen[CWL_OF[i]] > 0, $sformatf("cover: no CWL %0d", CWL_OF[i]));
    for (int i = 4; i <= 8; i++) check(gap_seen[i] > 0, $sformatf("cover: no bursts at the distance %0d", i));
    foreach (bank_seen[i]) check(bank_seen[i] > 0, $sformatf("cover: no bank %0d", i));
    foreach (row_bit_seen[i]) check(row_bit_seen[i] > 0, $sformatf("cover: no bit %0d of the row", i));
    for (int i = 3; i < 10; i++) check(col_bit_seen[i] > 0, $sformatf("cover: no bit %0d of the column", i));
    foreach (byte_kept[i]) check(byte_kept[i] > 0, $sformatf("cover: the byte %0d was never kept", i));
    check(pins_seen > 1000, "cover: hardly any data on the pins");
  endtask

  // The mistakes -----------------------------------------------------------------------------------------

  int    reports_before = 0, parts = 0;
  string part_name = "";

  // The reports of the part before are complete, and their number is the one that it announced
  task automatic part(input string name, input string labels);
    settle();
    parts++;
    part_name = name;
    reports_before = dram.reports;
    $display("PART %s: %s", name, labels);
  endtask

  task automatic expect_reports(input int number);
    settle();
    check(dram.reports - reports_before == number, $sformatf("part %s: %0d reports in the place of %0d", part_name, dram.reports - reports_before, number));
  endtask

  // The start is not complete, so a READ gets no answer
  task automatic deaf_read(input int unsigned number);
    activate(3'd3, 16'd9);
    send(1'b1, 3'd3, {3'd5, 14'h1000}, 40);
    drive_line(random_line(), '0);
    send(1'b1, 3'd3, {3'd4, 14'h1000}, 40);
    precharge_all();
    expect_reports(number);
    check(dram.read_line(1'b0, 2'd3, 16'd9, 10'd0) === 'x, $sformatf("part %s: a WRITE has had an effect", part_name));
  endtask

  // Everything of the start but its first step: CKE rises, and all the commands come
  task automatic start_without_reset();
    cursor += 8;
    catch_up();
    next_cke = 1'b1;
    cursor += 8;
    foreach (ORDER[i]) mrs(ORDER[i], mr[ORDER[i]]);
    zqcl();
  endtask

  // After a mistake that leaves the model at work: write and read back
  task automatic sound(input int number);
    activate(3'd6, 16'hBEE0);
    write(3'd6, 10'h3F8, random_line(), '0, 40);
    read(3'd6, 10'h3F8, 40);
    precharge(3'd6);
    expect_reports(number);
  endtask

  task automatic wrong_starts();
    automatic int order [7];
    automatic string text;
    settings(11, 0);
    // The reports: at the next MRS, at ZQCL, and at the READ
    for (int left_out = 0; left_out < 7; left_out++) begin
      part($sformatf("a start without MR%0d", ORDER[left_out]), "DRAM_MRS DRAM_START");
      power_up();
      foreach (ORDER[i]) if (i != left_out) mrs(ORDER[i], mr[ORDER[i]]);
      zqcl();
      deaf_read(left_out == 6 ? 2 : 3);
    end
    for (int first = 0; first < 6; first++) begin
      part($sformatf("MR%0d and MR%0d in the wrong order", ORDER[first], ORDER[first + 1]), "DRAM_MRS");
      power_up();
      order = ORDER;
      order[first] = ORDER[first + 1];
      order[first + 1] = ORDER[first];
      foreach (order[i]) mrs(order[i], mr[order[i]]);
      zqcl();
      sound(1);
    end
    part("a setting that the model does not have, and a second write that takes it back", "DRAM_MODE");
    power_up();
    foreach (ORDER[i]) mrs(ORDER[i], ORDER[i] == 4 ? 14'h1000 : mr[ORDER[i]]);
    mrs(4, mr[4]);
    zqcl();
    sound(1);
    part("a second write that brings such a setting", "DRAM_MODE DRAM_START");
    power_up();
    foreach (ORDER[i]) mrs(ORDER[i], mr[ORDER[i]]);
    mrs(4, 14'h1000);
    zqcl();
    deaf_read(2);
    part("a second write that does not make up for the order", "DRAM_MRS");
    power_up();
    mrs(3, mr[3]);
    mrs(5, mr[5]);
    foreach (ORDER[i]) if (i > 0) mrs(ORDER[i], mr[ORDER[i]]);
    zqcl();
    sound(1);
    part("MR7", "DRAM_MRS");
    mrs(7, 14'h0000);
    sound(1);
    part("a start without MRS", "DRAM_MRS DRAM_START");
    power_up();
    zqcl();
    deaf_read(2);
    part("a start without ZQCL", "DRAM_START");
    power_up();
    foreach (ORDER[i]) mrs(ORDER[i], mr[ORDER[i]]);
    deaf_read(2);
    part("ZQCL with A10 at 0", "DRAM_CMD DRAM_START");
    power_up();
    foreach (ORDER[i]) mrs(ORDER[i], mr[ORDER[i]]);
    send(1'b1, 3'd0, {3'd6, 14'h0000}, 40);
    deaf_read(3);
    part("CKE at 1 when RESET_n rises", "DRAM_CKE");
    settle();
    next_reset_n = 1'b0;
    cursor += 8;
    catch_up();
    next_reset_n = 1'b1;
    cursor += 8;
    foreach (ORDER[i]) mrs(ORDER[i], mr[ORDER[i]]);
    zqcl();
    content.delete();
    sound(1);
    part("a command at the edge at which CKE rises", "DRAM_CKE");
    next_cke = 1'b0;                               // with RESET_n at 0 this is no mistake
    next_reset_n = 1'b0;
    content.delete();
    cursor += 8;
    catch_up();
    next_reset_n = 1'b1;
    cursor += 8;
    send(1'b1, 3'd3, 17'd0, 0);
    catch_up();
    @(posedge pins.ck_t);                          // CKE changes together with this command
    next_cke = 1'b1;
    cursor += 8;
    foreach (ORDER[i]) mrs(ORDER[i], mr[ORDER[i]]);
    zqcl();
    sound(1);
    part("a command before CKE rises", "DRAM_CKE");
    next_cke = 1'b0;
    next_reset_n = 1'b0;
    content.delete();
    cursor += 8;
    catch_up();
    next_reset_n = 1'b1;
    cursor += 8;
    mrs(3, 14'h0000);
    catch_up();
    next_cke = 1'b1;
    cursor += 8;
    foreach (ORDER[i]) mrs(ORDER[i], mr[ORDER[i]]);
    zqcl();
    sound(1);
    part("CKE falls", "DRAM_CKE");
    next_cke = 1'b0;
    cursor += 8;
    catch_up();
    next_cke = 1'b1;
    cursor += 8;
    sound(1);
  endtask

  // One setting more than the model has, in a start of its own
  task automatic wrong_mode(input int number, input bit [13:0] value);
    settings(11, 0);
    mr[number] = value;
    part($sformatf("MR%0d = %h", number, value), "DRAM_MODE DRAM_START");
    start();
    deaf_read(2);
    settings(11, 0);
  endtask

  task automatic wrong_modes();
    // The bits that this bench holds for foreign to section 5.3, for MR0 to MR6
    automatic bit [13:0] bits [7] = '{14'h0088, 14'h28E0, 14'h3107, 14'h21DC, 14'h3DE3, 14'h3A1F, 14'h2380};
    foreach (bits[number]) for (int i = 0; i < 14; i++) if (bits[number][i]) begin
      settings(11, 0);
      wrong_mode(number, mr[number] ^ 14'(1 << i));
    end
    wrong_mode(0, 14'h1310);                       // the codes of CL from 16 on
    wrong_mode(0, 14'h2310);                       // write recovery 9
    wrong_mode(0, 14'h0313);                       // burst length 3
    wrong_mode(0, 14'h0210);                       // no reset of the DLL
    wrong_mode(1, 14'h0000);                       // no DLL
    wrong_mode(1, 14'h0019);                       // additive latency 3
    wrong_mode(6, 14'h1400);                       // distance of two columns 5
  endtask

  task automatic wrong_commands();
    automatic logic [127:0] line;
    automatic logic [16:0] a;
    settings(12, 1);
    start();
    part("READ from a closed bank", "DRAM_BANK");
    expect_line('x, 4);
    send(1'b1, 3'd3, {3'd5, 14'h1008}, 40);
    sound(1);
    part("WRITE to a closed bank", "DRAM_BANK");
    activate(3'd3, 16'd44);
    write(3'd3, 10'h008, random_line(), '0, 40);
    precharge(3'd3);
    drive_line(random_line(), '0);
    send(1'b1, 3'd3, {3'd4, 14'h1008}, 40);
    activate(3'd3, 16'd44);
    read(3'd3, 10'h008, 40);
    precharge(3'd3);
    sound(1);
    part("ACTIVATE for an open bank", "DRAM_BANK");
    activate(3'd3, 16'd44);
    activate(3'd3, 16'd45);
    expect_line('x, 4);                            // no one can say which row is open
    send(1'b1, 3'd3, {3'd5, 14'h1008}, 40);
    drive_line(random_line(), '0);
    send(1'b1, 3'd3, {3'd4, 14'h1008}, 40);
    precharge(3'd3);
    activate(3'd3, 16'd44);
    read(3'd3, 10'h008, 40);
    precharge(3'd3);
    activate(3'd3, 16'd45);
    read(3'd3, 10'h008, 40);
    precharge(3'd3);
    sound(1);
    part("REFRESH with an open bank", "DRAM_BANK");
    activate(3'd3, 16'd44);
    refresh();
    precharge(3'd3);
    sound(1);
    part("MRS with an open bank", "DRAM_BANK");
    activate(3'd3, 16'd44);
    mrs(3, 14'h0000);
    precharge(3'd3);
    sound(1);
    part("ZQCL with an open bank", "DRAM_BANK");
    activate(3'd3, 16'd44);
    zqcl();
    precharge(3'd3);
    sound(1);
    part("the codes 3 and 7", "DRAM_CMD");
    send(1'b1, 3'd3, {3'd3, 14'h0000}, 8);
    send(1'b1, 3'd3, {3'd7, 14'h0400}, 8);
    sound(2);
    part("auto precharge", "DRAM_CMD");
    activate(3'd3, 16'd44);
    expect_line(known(place(3'd3, 10'h008)), 4);
    send(1'b1, 3'd3, {3'd5, 14'h1408}, 40);
    precharge(3'd3);
    sound(1);
    part("a column in the middle of a line", "DRAM_ADDR");
    activate(3'd3, 16'd44);
    for (int i = 0; i < 3; i++) begin
      expect_line('x, 4);
      send(1'b1, 3'd3, {3'd5, 14'h1008 | 14'(1 << i)}, 40);
      drive_line(random_line(), '0);
      send(1'b1, 3'd3, {3'd4, 14'h1008 | 14'(1 << i)}, 40);
    end
    read(3'd3, 10'h008, 40);
    precharge(3'd3);
    sound(6);
    part("a row that the DRAM does not have", "DRAM_ADDR");
    settle();
    send(1'b0, 3'd3, 17'h1002C, 11);
    expect_line('x, 4);
    send(1'b1, 3'd3, {3'd5, 14'h1008}, 40);
    precharge(3'd3);
    settle();
    dram.row_bits = 14;
    activate(3'd3, 16'h4000);
    precharge(3'd3);
    activate(3'd3, 16'h8000);
    precharge(3'd3);
    activate(3'd3, 16'h3FFF);
    precharge(3'd3);
    settle();
    dram.row_bits = 15;
    activate(3'd3, 16'h8000);
    precharge(3'd3);
    activate(3'd3, 16'h7FFF);
    precharge(3'd3);
    settle();
    dram.row_bits = 16;
    sound(4);
    part("a pin of a command at X or Z", "DRAM_PIN");
    for (int i = 0; i < 17; i++) begin
      a = {3'd2, 14'h0000};
      a[i] = i[0] ? 1'bx : 1'bz;
      send(1'b1, 3'd0, a, 8);
    end
    send(1'bx, 3'd0, {3'd2, 14'h0000}, 8);
    send(1'b1, 3'b0x0, {3'd2, 14'h0000}, 8);
    send(1'b1, 3'b00x, {3'd2, 14'h0000}, 8);
    send(1'b1, 3'bx00, {3'd2, 14'h0000}, 8);
    tape[cursor % SIZE].cs_n = 1'bx;
    cursor += 8;
    sound(22);
    part("CKE at X", "DRAM_PIN");
    next_cke = 1'bx;
    cursor += 8;
    catch_up();
    next_cke = 1'b1;
    cursor += 8;
    sound(1);
  endtask

  // What the content is after data in the wrong place
  // An edge of a strobe goes from one level to the other at one time. A pair that has no level before it, if only for 1 ps, gives
  // no edge, and the byte that belongs to this edge is lost (section 2.4). Its neighbours are not
  task automatic lost_edges();
    automatic logic [127:0] line, stored;
    automatic int earlier, lost = 0;
    part("a strobe has no level for 1 or 2 ps before one of its edges", "DRAM_DATA");
    for (int at = 0; at < 8; at++) for (int lane = 0; lane < 2; lane++) for (int kind = 0; kind < 4; kind++) begin
      line = random_line();
      earlier = dram.reports;
      catch_up();
      gap_edge = 2 * (cursor + cwl + al) + at - 1;
      gap_lanes = 2'b01 << lane;
      gap_ps = 1 + kind / 2;
      gap_value = kind % 2 == 0 ? 1'bz : 1'bx;
      drive_line(line, '0);
      send(1'b1, 3'd4, {3'd4, 14'h1020}, 40);
      stored = line;
      stored[8 * (2 * at + lane) +: 8] = 'x;
      content[place(3'd4, 10'h020)] = stored;
      read(3'd4, 10'h020, 40);
      catch_up();
      lost++;
      check(dram.reports == earlier + 1 && dram.read_line(1'b1, 2'd0, row_of[4], 10'h020) === stored,
            $sformatf("%0d reports for %0d ps without a level before the edge %0d of the strobe %0d", dram.reports - earlier, gap_ps, at, lane));
    end
    gap_edge = -1;
    expect_reports(64);
    check(lost == 64, "cover: an edge of a strobe is missing");
  endtask

  task automatic wrong_data();
    automatic logic [127:0] line = random_line(), other = random_line(), stored;
    settings(11, 2);
    start();
    activate(3'd4, 16'd99);
    part("write data one clock late", "DRAM_DATA");
    drive_line(line, '0, 4, 1);
    send(1'b1, 3'd4, {3'd4, 14'h1010}, 40);
    content[place(3'd4, 10'h010)] = {line[95:0], 32'hx};
    read(3'd4, 10'h010, 40);
    expect_reports(1);
    part("write data one clock early", "DRAM_DATA");
    drive_line(line, '0, 4, -1);
    send(1'b1, 3'd4, {3'd4, 14'h1018}, 40);
    content[place(3'd4, 10'h018)] = {32'hx, line[127:32]};
    read(3'd4, 10'h018, 40);
    expect_reports(1);
    part("no strobe for one half", "DRAM_DATA");
    drive_line(line, '0, 4, 0, 2'b01);
    send(1'b1, 3'd4, {3'd4, 14'h1020}, 40);
    for (int i = 0; i < 8; i++) stored[16 * i +: 16] = {8'hx, line[16 * i +: 8]};
    content[place(3'd4, 10'h020)] = stored;
    read(3'd4, 10'h020, 40);
    expect_reports(1);
    lost_edges();
    part("unknown data", "DRAM_DATA");
    stored = line;
    stored[37] = 1'bx;
    write(3'd4, 10'h028, stored, '0, 40);
    read(3'd4, 10'h028, 40);
    expect_reports(1);
    part("unknown data that the mask keeps out", "");
    write(3'd4, 10'h028, line, '0, 40);
    write(3'd4, 10'h028, stored, 16'h0010, 40);
    read(3'd4, 10'h028, 40);
    expect_reports(0);
    part("an unknown mask", "DRAM_DATA");
    drive_line(line, 16'bx, 4);
    content[place(3'd4, 10'h030)] = 'x;
    send(1'b1, 3'd4, {3'd4, 14'h1030}, 40);
    read(3'd4, 10'h030, 40);
    expect_reports(1);
    // Two bursts at one time spoil each other. The limit itself is not the work of the model
    part("two READs at a distance of 2", "");
    write(3'd4, 10'h038, line, '0, 40);
    write(3'd4, 10'h040, other, '0, 40);
    read(3'd4, 10'h038, 2);
    read(3'd4, 10'h040, 0);
    for (int i = 0; i < 2; i++) rd_data[(cursor + cl + i) % SIZE] = 'x;
    cursor += 40;
    expect_reports(0);
    part("two WRITEs at a distance of 2", "DRAM_DATA");
    write(3'd4, 10'h048, line, '0, 2);
    write(3'd4, 10'h050, other, '0, 40);
    content[place(3'd4, 10'h048)] = {64'hx, line[63:0]};
    read(3'd4, 10'h048, 40);
    read(3'd4, 10'h050, 40);
    expect_reports(1);
    part("a READ before the data of a WRITE to its line", "");
    drive_line(other, '0);
    send(1'b1, 3'd4, {3'd4, 14'h1050}, cwl + 4 + cl);
    settle();
    drive_line(line, '0);
    send(1'b1, 3'd4, {3'd4, 14'h1050}, 1);         // the PHY has the pins while the DRAM waits, so the READ is far too early for a real device
    cursor += cwl + 2;
    expect_line('x, 4);
    send(1'b1, 3'd4, {3'd5, 14'h1050}, 40);
    content[place(3'd4, 10'h050)] = line;
    read(3'd4, 10'h050, 40);
    expect_reports(0);
    precharge_all();
    part("RESET_n at X, and a whole start without a reset", "DRAM_PIN DRAM_START DRAM_CKE");
    next_reset_n = 1'bx;
    cursor += 8;
    settle();
    check(dram.read_line(1'b1, 2'd0, 16'd99, 10'h050) === 'x, "the content after RESET_n at X");
    next_reset_n = 1'b1;
    expect_reports(3);                             // nobody can say whether this was a reset
    start_without_reset();
    deaf_read(4);
  endtask

  // The switch that takes the DRAM off the pins ------------------------------------------------------------

  // RESET_n in bit 0 and CKE in bit 1: all 12 changes between the four values. A DRAM forbids those from 0 to 3, 3 to 1 and 2 to 3
  localparam bit [1:0] WALK [13] = '{0, 1, 0, 2, 0, 3, 1, 2, 1, 3, 2, 3, 0};
  localparam string WALK_LABELS = "DRAM_CKE DRAM_MRS DRAM_CMD DRAM_PIN DRAM_BANK DRAM_DATA";
  localparam int    WALK_REPORTS = 8;              // 3 for CKE, and one for each of the five wrong commands

  // These changes, then a start, a WRITE and a READ that are right, and five wrong commands. An answer comes only from a DRAM
  // that is there. Without one look() wants Z at every clock
  task automatic walk(input bit there);
    automatic bit [15:0] changed = '0;
    foreach (WALK[i]) begin
      catch_up();
      if (i > 0) changed[{next_cke, next_reset_n, WALK[i]}] = 1'b1;
      {next_cke, next_reset_n} = WALK[i];
      cursor += 8;
    end
    check($countones(changed) == 12, "cover: a change of RESET_n and CKE is missing");
    start();
    activate(3'd1, 16'd3);
    write(3'd1, 10'h008, random_line(), '0, 40);
    if (there) read(3'd1, 10'h008, 40);
    else send(1'b1, 3'd1, {3'd5, 14'h1008}, 40);
    precharge_all();
    mrs(7, 14'h0000);
    send(1'b1, 3'd0, {3'd3, 14'h0000}, 8);         // no command has this code
    send(1'b1, 3'd0, {3'd2, 14'bx}, 8);
    if (there) expect_line('x, 4);
    send(1'b1, 3'd5, {3'd5, 14'h1008}, 40);        // the bank is closed
    activate(3'd1, 16'd3);
    if (there) content[place(3'd1, 10'h010)] = 'x;
    send(1'b1, 3'd1, {3'd4, 14'h1010}, 40);        // no strobes come
    precharge(3'd1);
  endtask

  // 1 ps after an edge of the clock, so that nothing else happens at the same time
  task automatic set_attached(input bit there);
    catch_up();
    #1ps dram.attached = there;
    foreach (rd_on[i]) rd_on[i] = 1'b0;
    content.delete();
    #1ps;
    cursor += 8;
  endtask

  task automatic no_state();
    automatic int unsigned commands = 0;
    foreach (dram.seen[i]) commands += dram.seen[i];
    check(pins.dq === 'z && pins.dqs_t === 'z && pins.dqs_c === 'z, "the DRAM has gone and drives a pin");
    check(dram.mode_set == 0 && dram.open == 0 && dram.cl == 0 && dram.cwl == 0 && commands == 0 && !dram.busy(), "the DRAM has gone and keeps a state");
    dram.write_line(1'b0, 2'd1, 16'd3, 10'h008, '1);
    dram.write_byte(1'b0, 2'd1, 16'd3, 10'h008, 1'b0, 8'h55);
    check(dram.read_line(1'b0, 2'd1, 16'd3, 10'h008) === 'x, "the DRAM has gone and keeps content");
  endtask

  task automatic off_the_pins();
    settings(11, 0);
    part("all changes of RESET_n and CKE, and wrong commands, with the DRAM", WALK_LABELS);
    walk(1'b1);
    expect_reports(WALK_REPORTS);
    part("the DRAM goes in the middle of a READ, and all this comes again", "");
    start();
    activate(3'd1, 16'd3);
    write(3'd1, 10'h008, random_line(), '0, 40);
    read(3'd1, 10'h008, cl + 3);
    catch_up();
    #1ps check(pins.dq !== 'z && pins.dqs_t === 2'b11, "cover: the DRAM does not drive the pins when it goes");
    set_attached(1'b0);
    no_state();
    walk(1'b0);
    expect_reports(0);
    no_state();
    // The DRAM comes to pins that look as if it had been at work all the time. It was not, and a READ gets no answer
    part("the DRAM comes back while RESET_n and CKE are 1", "DRAM_START DRAM_CKE DRAM_MRS");
    set_attached(1'b1);
    check(dram.reports - reports_before == 2, "RESET_n and CKE at 1 are reported at once when the DRAM comes back");
    deaf_read(5);
    // RESET_n was at 0, but while no DRAM was there. So the start lacks its first step, although it looks whole at the pins
    part("the DRAM comes back while RESET_n is 1, and a whole start follows without a reset", "DRAM_START");
    start();
    activate(3'd1, 16'd3);
    write(3'd1, 10'h008, random_line(), '0, 40);
    set_attached(1'b0);
    next_reset_n = 1'b0;
    next_cke = 1'b0;
    cursor += 8;
    catch_up();
    next_reset_n = 1'b1;
    cursor += 8;
    set_attached(1'b1);
    check(dram.reports - reports_before == 1, "RESET_n at 1 is reported at once when the DRAM comes back");
    start_without_reset();
    deaf_read(2);
    for (int whole = 1; whole >= 0; whole--) begin
      part(whole == 1 ? "the DRAM comes back while RESET_n is 0" : "the DRAM comes back while RESET_n is 0, and the start has no MRS",
           whole == 1 ? "" : "DRAM_MRS DRAM_START");
      start();
      activate(3'd1, 16'd3);
      write(3'd1, 10'h008, random_line(), '0, 40);
      set_attached(1'b0);
      next_reset_n = 1'b0;
      next_cke = 1'b0;
      cursor += 8;
      set_attached(1'b1);
      next_reset_n = 1'b1;                         // RESET_n was 0 before this for a DRAM that is there
      cursor += 8;
      catch_up();
      next_cke = 1'b1;
      cursor += 8;
      if (whole == 1) foreach (ORDER[i]) mrs(ORDER[i], mr[ORDER[i]]);
      zqcl();
      if (whole == 1) begin
        activate(3'd1, 16'd3);
        read(3'd1, 10'h008, 40);                   // X: the content from before is gone
        precharge(3'd1);
        sound(0);
      end else deaf_read(2);
    end
    part("all changes and wrong commands once more, with the DRAM", WALK_LABELS);
    walk(1'b1);
    expect_reports(WALK_REPORTS);
  endtask

  task automatic mistakes();
    catch_up();
    part("power without RESET_n at 0", "DRAM_START");
    next_cke = 1'b0;
    cursor += 8;
    catch_up();
    next_reset_n = 1'b1;
    expect_reports(1);
    settings(11, 0);
    part("a whole start after that, still without RESET_n at 0", "DRAM_START");
    start_without_reset();
    deaf_read(1);
    wrong_starts();
    wrong_modes();
    wrong_commands();
    wrong_data();
    off_the_pins();
    part("the end", "");
    settings(11, 0);
    start();
    sound(0);
    check(parts > 60, "cover: parts are missing");
  endtask

  initial begin
    if (FAULTS) mistakes();
    else legal();
    settle();
    $display("CHECKS %0d", checks);
    $finish;
  end
endmodule
