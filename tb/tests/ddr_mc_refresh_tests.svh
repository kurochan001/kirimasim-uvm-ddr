// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The enable, the disable and the refresh (sections 5.1, 5.8 and 9.2). The scoreboard judges the debt and the deadlines to the
// cycle, and the two ddr_rules judge the distances against the programmed interval and against the device. These tests bring the
// block into the states that the rules are about.

// EN-01: 20 writes to all eight banks, read back, and then three intervals without a request
class t_enable extends ddr_mc_base_test;
  protected int intervals = 3;

  `uvm_component_utils(t_enable)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.map_mode = $urandom_range(2);
    settings.postpone = $urandom_range(7);
  endfunction

  virtual task body();
    ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes"), reads = ddr_mc_list_seq::type_id::create("reads");
    ddr_mc_mirror   mirror = new;
    bit [31:0]      value;
    bit [7:0]       banks;
    bit             refused;
    int             earlier, interval;
    goals.need("each bank was used"); goals.need("each idle interval had its REFRESH");
    start_dram();
    raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value);
    if (value[7:4] != 0) `uvm_error("DEBT", $sformatf("STATUS.REF_DEBT is %0d right after the enable", value[7:4]))
    for (int n = 0; n < 20; n++) begin
      addr_t  addr = line_in_bank(3'(n));
      place_t place = place_of(2'(settings.map_mode), addr);
      banks[{place.group, place.bank}] = 1'b1;
      void'(writes.add(1'b1, $urandom_range(15), addr, 2));
      void'(reads.add(1'b0, $urandom_range(15), addr, 2));
    end
    run_axi(writes);
    mirror.write_all(writes);
    run_axi(reads);
    mirror.compare_all(reads);
    goals.hit("each bank was used", banks == 8'hff);
    // Section 5.8: without a request each interval is paid at once. The first wait ends in the middle of an interval
    read_interval(interval);
    wait_served();
    clk_rst.wait_cycles(interval);
    earlier = refreshes();
    repeat (2 * interval) if (refreshes() == earlier) clk_rst.wait_cycles(1);
    clk_rst.wait_cycles(interval / 2);
    earlier = refreshes();
    for (int n = 1; n <= intervals; n++) begin
      clk_rst.wait_cycles(interval);
      if (refreshes() != earlier + n) `uvm_error("IDLE_REFRESH", $sformatf("%0d REFRESH commands came in %0d idle intervals", refreshes() - earlier, n))
    end
    goals.hit("each idle interval had its REFRESH", refreshes() == earlier + intervals);
  endtask

  // A random line that the map in use puts into this bank
  protected function addr_t line_in_bank(bit [2:0] bank);
    place_t place;
    repeat (1000) begin
      line_in_bank = addr_t'($urandom) & addr_t'(32'h3fff_fff0);
      place = place_of(2'(settings.map_mode), line_in_bank);
      if ({place.group, place.bank} == bank) break;
    end
  endfunction
endclass

// ... and with an interval that needs all 13 bits of its counter. Two of them, since they are long
class t_enable_long extends t_enable;
  `uvm_component_utils(t_enable_long)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.trefi = $urandom_range(5000, 4097);
    intervals = 2;
  endfunction
endclass

// What the tests with a stream of requests share: reads and writes to a few rows without a gap, until the test ends them. A gap
// would let the block pay its debt.
virtual class ddr_mc_stream_test extends ddr_mc_base_test;
  protected ddr_mc_traffic_seq stream;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // It returns at once, and end_stream() returns when each burst has its answer
  protected task start_stream();
    stream = ddr_mc_traffic_seq::type_id::create("stream");
    stream.count = 1_000_000; stream.longest = 8; stream.longs = 0; stream.late_address = 0; stream.late_data = 0;
    stream.spread(settings.map_rows < 0 ? 2 : settings.map_rows, 1, 4);
    fork
      run_axi(stream);
    join_none
  endtask

  protected task end_stream();
    stream.stop_here();
    foreach (stream.sent[n]) stream.sent[n].wait_end();
    wait_served();
  endtask
endclass

// REF-01: requests wait all the time for twelve intervals of the device, with the longest POSTPONE. REF-07: the pins see it all.
// At first and at the end each request needs another row of one bank, which has fewer commands to simulate, and the block has a
// request that waits all the same. Between them, when the eighth interval ends, comes traffic at the full rate.
class t_refresh_load extends ddr_mc_stream_test;
  protected addr_t rows[$], places[$];                 // the same place in 8 rows of one bank, and those of the full rate

  `uvm_component_utils(t_refresh_load)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.postpone = 7;
  endfunction

  virtual task body();
    int interval, earlier;
    goals.need("at least three refreshes waited at one time"); goals.need("a REFRESH came at the full rate");
    start_dram();
    read_interval(interval);
    fill_rows();
    start_stream();
    crowd_one_bank();
    clk_rst.wait_cycles(6 * interval);
    full_rate();
    clk_rst.wait_cycles(interval / 2);
    earlier = refreshes();
    clk_rst.wait_cycles(5 * interval / 2);
    goals.hit("a REFRESH came at the full rate", refreshes() > earlier);
    crowd_one_bank();
    clk_rst.wait_cycles(3 * interval);
    end_stream();
    goals.hit("at least three refreshes waited at one time", env.scoreboard.most_owed >= 3);
    `uvm_info("OWED", $sformatf("%0s: up to %0d refreshes waited", settings.speed.name(), env.scoreboard.most_owed), UVM_LOW)
  endtask

  protected task fill_rows();
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    for (int n = 0; n < 8; n++) begin
      rows.push_back(addr_t'(32'h0123_4000 + 32'h4000 * n));
      void'(fill.add(1'b1, n, rows[n], 32));
    end
    run_axi(fill);
  endtask

  // The stream goes on with bursts of one or two beats, once it has written its own lines
  protected task crowd_one_bank();
    repeat (longest_wait) if (!stream.filled) clk_rst.wait_cycles(1);
    if (places.size() == 0) places = stream.patches;
    stream.patches = rows; stream.longest = 2;
  endtask

  protected task full_rate();
    stream.patches = places; stream.longest = 8;
  endtask
endclass

// ... and at the other speed
class t_refresh_load_2400 extends t_refresh_load;
  `uvm_component_utils(t_refresh_load_2400)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.speed = DDR4_2400;
  endfunction
endclass

// REF-01 with a short interval: the refresh becomes urgent under load, with POSTPONE at 0, at 7 and at three values between them
class t_refresh_urgent extends ddr_mc_stream_test;
  `uvm_component_utils(t_refresh_urgent)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.speed = $urandom_range(1) ? DDR4_2400 : DDR4_1600;
    settings.trefi = 200;
  endfunction

  virtual task body();
    int between[6] = '{1, 2, 3, 4, 5, 6}, postpone[5], times;
    goals.need("a refresh was urgent with each POSTPONE"); goals.need("a debt of 8 was reached");
    start_dram();
    between.shuffle();
    postpone = '{0, 7, between[0], between[1], between[2]};
    postpone.shuffle();
    foreach (postpone[n]) begin
      bit        refused;
      bit [31:0] value;
      int        urgent_before = env.scoreboard.refresh_time.urgent_times;
      disable_block();
      raw_access(1'b1, R_REFRESH, 32'(postpone[n]) << 16 | 32'd200, 4'hf, refused, value);
      if (refused) `uvm_error("REFRESH_REFUSED", "the block refused REFRESH while it is disabled")
      resume_block();
      start_stream();
      clk_rst.wait_cycles((postpone[n] + 4) * 200);
      end_stream();
      if (env.scoreboard.refresh_time.urgent_times > urgent_before) times++;
    end
    goals.hit("a refresh was urgent with each POSTPONE", times == 5);
    goals.hit("a debt of 8 was reached", env.scoreboard.most_owed == 8);
  endtask
endclass

// REF-02: a debt from a time with traffic is paid in one go when the traffic stops. The rounds differ in what comes then: nothing,
// a read during TRFC after the second REFRESH, or a write whose address is taken and whose data is held back. Section 1.4: until
// its last beat this write does not wait, so the block has to pay meanwhile.
//
// TRFC and TREFI are short, so that many intervals end while the block pays. Some of them end at the edge at which a unit is
// retired, and no refresh may get lost there (section 5.8). STATUS shows the debt after each of them.
class t_refresh_idle extends ddr_mc_stream_test;
  protected int rounds = 18, period;

  `uvm_component_utils(t_refresh_idle)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    period = $urandom_range(80, 64);
    settings.trefi = period;
    settings.postpone = 7;
    cfg.apb.err_mode = APB_ERR_TO_SEQ;
  endfunction

  virtual task body();
    limits_t l = device_limits(1600);
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill");
    goals.need("a debt of 5 was paid in one go"); goals.need("a request came in between two payments"); goals.need("the block paid while a write held its data back");
    goals.need("an interval ended within 3 cycles before a REFRESH that paid another one");
    start_dram();
    disable_block();
    l.trfc = 64;                                       // 16 cycles, and with the 40 of section 5.8 less than any TREFI
    write_limits(l);
    rules.set_limits(l);
    resume_block();
    for (int k = 0; k < 16; k++) void'(fill.add(1'b1, k, 32'h1000 * k, 8));
    run_axi(fill);
    for (int n = 0; n < rounds; n++) begin
      int owed, before_it;
      start_stream();
      repeat (longest_wait) begin
        if (env.scoreboard.owed() >= 5) break;
        clk_rst.wait_cycles(1);
      end
      clk_rst.wait_cycles($urandom_range(20));
      end_stream();
      owed = env.scoreboard.owed(); before_it = refreshes();
      case (n % 3)
        0: begin
          read_status(120);
          goals.hit("a debt of 5 was paid in one go", owed >= 4 && refreshes() - before_it >= 5);
        end
        1: begin
          ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
          void'(one.add(1'b0, 1, 32'h1000 * $urandom_range(15), $urandom_range(8, 1)));
          repeat (4 * period) if (refreshes() < before_it + 2) clk_rst.wait_cycles(1);
          clk_rst.wait_cycles($urandom_range(10));
          goals.hit("a request came in between two payments", env.scoreboard.owed() > 0);
          run_axi(one);
          read_status(100);
        end
        default: begin
          ddr_mc_list_seq one = ddr_mc_list_seq::type_id::create("one");
          axi4_mgr_item   t = one.add(1'b1, 1, 32'h1000 * $urandom_range(15), $urandom_range(8, 1));
          t.data_wait = 300;
          run_axi(one);
          goals.hit("the block paid while a write held its data back", refreshes() - before_it >= 5);
        end
      endcase
    end
    goals.hit("an interval ended within 3 cycles before a REFRESH that paid another one", env.scoreboard.paid_at_an_end > 0);
    `uvm_info("PAID", $sformatf("TREFI %0d: %0d intervals ended within 3 cycles before a REFRESH that paid another one", period, env.scoreboard.paid_at_an_end), UVM_LOW)
  endtask

  protected task read_status(int cycles);
    bit        refused;
    bit [31:0] value;
    int        from = clk_rst.cycle;
    while (clk_rst.cycle < from + cycles) raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value, 0);
  endtask
endclass

// EN-03: the block is disabled with 8 reads and 8 writes outstanding, some of which hold their data back. Software sends the
// REFRESH commands of the time without the block and enables it again, and the next round ends before an interval of the refresh
// is over. The DRAM keeps its content all the time, and the checker at the pins sees the REFRESH commands of both.
class t_disable extends ddr_mc_base_test;
  protected int rounds = 11;

  `uvm_component_utils(t_disable)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.speed = $urandom_range(1) ? DDR4_2400 : DDR4_1600;
    settings.map_mode = $urandom_range(2);
    settings.postpone = $urandom_range(7);
  endfunction

  virtual task body();
    ddr_mc_mirror   mirror = new;
    addr_t          base = addr_t'($urandom) & addr_t'(32'h3fff_0000);
    ddr_mc_list_seq fill = ddr_mc_list_seq::type_id::create("fill"), look = ddr_mc_list_seq::type_id::create("look");
    int             interval;
    goals.need("8 reads and 8 writes were outstanding at a disable"); goals.need("a write still held data back at a disable");
    goals.need("software sent a REFRESH, and the block sent one"); goals.need("a round ended before an interval was over");
    start_dram();
    read_interval(interval);
    for (int k = 0; k < 16; k++) void'(fill.add(1'b1, k, base + addr_t'(32'h1000 * k), 40));
    run_axi(fill);
    mirror.write_all(fill);
    for (int n = 0; n < rounds; n++) begin
      ddr_mc_list_seq many = ddr_mc_list_seq::type_id::create("many");
      int             from = clk_rst.cycle, open_reads, open_writes;
      // Eight writes to pages of their own, and eight reads of other pages
      for (int k = 0; k < 8; k++) begin
        axi4_mgr_item w = many.add(1'b1, k, base + addr_t'(32'h1000 * (n % 2 * 8 + k)), $urandom_range(40, 4)), r;
        if (k >= 6) w.data_wait = $urandom_range(200, 40);
        r = many.add(1'b0, 8 + k, base + addr_t'(32'h1000 * ((n + 1) % 2 * 8 + k)), $urandom_range(40, 4));
      end
      fork
        run_axi(many);
        begin
          repeat (longest_wait / 10) begin
            env.scoreboard.outstanding(open_reads, open_writes);
            if (open_reads == 8 && open_writes == 8) break;
            clk_rst.wait_cycles(1);
          end
          goals.hit("8 reads and 8 writes were outstanding at a disable", open_reads == 8 && open_writes == 8);
          goals.hit("a write still held data back at a disable", env.scoreboard.missing_data() > 0);
          disable_block();
        end
      join
      foreach (many.items[k]) if (many.items[k].write) mirror.write(many.items[k]); else mirror.compare(many.items[k]);
      goals.hit("a round ended before an interval was over", clk_rst.cycle - from < interval);
      if (n % 5 == 4) clk_rst.wait_cycles($urandom_range(3 * interval));
      resume_block();
    end
    for (int k = 0; k < 16; k++) void'(look.add(1'b0, k, base + addr_t'(32'h1000 * k), 40));
    run_axi(look);
    mirror.compare_all(look);
    clk_rst.wait_cycles(2 * interval);
    goals.hit("software sent a REFRESH, and the block sent one", env.scoreboard.software_refreshes > 0 && refreshes() > env.scoreboard.software_refreshes);
  endtask
endclass

// REF-07 over many hand-overs, with the tREFI of the device and the longest POSTPONE. The data has to stay all the time, and the checker
// at the pins counts the REFRESH commands of the block and of software together. First 8 and then 9 hand-overs follow each other at once:
// who takes each of them for a whole interval sends more than 16 REFRESH commands in two of them. Then each round ends before its
// interval does, so the block never sends a REFRESH: who forgets these parts of intervals leaves the DRAM without one. After that the
// block is off for longer. At the end it is disabled under load, when it has put off three refreshes, and has to send them itself.
class t_hand_over extends ddr_mc_base_test;
  localparam int LINES = 20, CONFLICTS = 600;

  protected ddr_mc_mirror mirror;
  protected addr_t        lines[LINES];                // the last 8 are in rows of one bank

  `uvm_component_utils(t_hand_over)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    settings.postpone = 7;                             // the longest gap that the block may leave
  endfunction

  virtual task body();
    ddr_mc_list_seq writes = ddr_mc_list_seq::type_id::create("writes");
    int             whole = account.interval, from, by_block, by_software, parts = 0;
    goals.need("8 and 9 hand-overs came in less than two intervals"); goals.need("software alone paid for more than 9 intervals"); goals.need("software paid for a time without the block");
    goals.need("the block sent the refreshes that it had put off after a disable"); goals.need("the data was read after the last enable of each part");
    mirror = new;
    start_dram();
    foreach (lines[n]) begin
      lines[n] = addr_t'(32'h0123_4000 + 32'h4000 * n);
      if (n < LINES - 8) lines[n] = addr_t'($urandom_range(32'h3fff_ffff)) & ~addr_t'(32'h1ff) | addr_t'(16 * (n + 1));      // no two are the same
      void'(writes.add(1'b1, n % 16, lines[n], 2));
    end
    run_axi(writes);
    mirror.write_all(writes);

    for (int rounds = 8; rounds <= 9; rounds++) begin
      from = clk_rst.cycle;
      repeat (rounds) begin disable_block(); resume_block(); end
      goals.hit("8 and 9 hand-overs came in less than two intervals", rounds == 9 && clk_rst.cycle - from < 2 * whole);
      if (clk_rst.cycle - from >= 2 * whole) `uvm_error("ROUNDS", $sformatf("%0d hand-overs took %0d cycles", rounds, clk_rst.cycle - from))
      read_back();
    end

    disable_block();
    resume_block();
    clk_rst.wait_cycles(ddr_mc_scoreboard::AHEAD + 1);
    by_software = env.scoreboard.software_refreshes; by_block = refreshes() - by_software; from = clk_rst.cycle;
    while (clk_rst.cycle - from < 10 * whole) begin
      clk_rst.wait_cycles($urandom_range(9 * whole / 10, 3 * whole / 4));
      disable_block();
      resume_block();
      parts++;
    end
    clk_rst.wait_cycles(ddr_mc_scoreboard::AHEAD + 1);
    `uvm_info("PARTS", $sformatf("%0d parts of intervals in %0d cycles: %0d REFRESH commands of software and %0d of the block", parts, clk_rst.cycle - from,
      env.scoreboard.software_refreshes - by_software, refreshes() - env.scoreboard.software_refreshes - by_block), UVM_LOW)
    goals.hit("software alone paid for more than 9 intervals", refreshes() - env.scoreboard.software_refreshes == by_block);
    read_back();

    disable_block();
    clk_rst.wait_cycles($urandom_range(4 * whole, 3 * whole));
    by_software = env.scoreboard.software_refreshes;
    resume_block();
    clk_rst.wait_cycles(ddr_mc_scoreboard::AHEAD + 1);
    goals.hit("software paid for a time without the block", env.scoreboard.software_refreshes - by_software >= 3);
    read_back();

    disable_under_load();
    read_back();
    goals.hit("the data was read after the last enable of each part", mirror.compared == (5 * LINES + CONFLICTS) * 16 && mirror.wrong == 0);
  endtask

  // Each read needs another row of one bank, so a request waits all the time, and the block puts its refreshes off
  protected task disable_under_load();
    ddr_mc_list_seq reads = ddr_mc_list_seq::type_id::create("conflicts");
    bit             refused;
    bit [31:0]      value;
    int             by_block;
    for (int n = 0; n < CONFLICTS; n++) void'(reads.add(1'b0, n % 16, lines[LINES-1-n%8], 2));
    fork
      run_axi(reads);
    join_none
    do begin
      clk_rst.wait_cycles(50);
      raw_access(1'b0, R_STATUS, 0, 4'hf, refused, value);
    end while (value[7:4] < 3 && !reads.items[CONFLICTS-20].completed());
    by_block = refreshes() - env.scoreboard.software_refreshes;
    `uvm_info("PUT_OFF", $sformatf("the block is disabled with %0d refreshes put off", value[7:4]), UVM_LOW)
    disable_block();
    clk_rst.wait_cycles(ddr_mc_scoreboard::AHEAD + 1);
    `uvm_info("PUT_OFF", $sformatf("after that it has sent %0d", refreshes() - env.scoreboard.software_refreshes - by_block), UVM_LOW)
    goals.hit("the block sent the refreshes that it had put off after a disable", refreshes() - env.scoreboard.software_refreshes - by_block >= 3);
    resume_block();
    foreach (reads.items[n]) reads.items[n].wait_end();
    mirror.compare_all(reads);
    wait_served();
  endtask

  protected task read_back();
    ddr_mc_list_seq reads = ddr_mc_list_seq::type_id::create("reads");
    foreach (lines[n]) void'(reads.add(1'b0, n % 16, lines[n], 2));
    run_axi(reads);
    mirror.compare_all(reads);
    wait_served();
  endtask
endclass

// ... and at the other speed
class t_hand_over_2400 extends t_hand_over;
  `uvm_component_utils(t_hand_over_2400)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    settings.speed = DDR4_2400;
  endfunction
endclass
