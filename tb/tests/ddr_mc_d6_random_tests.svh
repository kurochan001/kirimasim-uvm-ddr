// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Step D6, random traffic over everything at once: the item RND-01. The scoreboard, the two ddr_rules and the assertions judge these tests.
// The tests themselves only see to it that the traffic has what the item names.

// Bursts of each length, each start and each reason for a refusal. One burst of eight is refused and one of four of the others has a planned
// form. Both go through all their forms in turn, from a random one on, so that none is left to luck. All other bursts are random.
class ddr_mc_mixed_seq extends ddr_mc_refused_seq;
  localparam int REASONS = 7, FORMS = 36;

  int reason_turn, form_turn;
  int refused_forms[2][REASONS], served_forms[FORMS];

  `uvm_object_utils(ddr_mc_mixed_seq)

  function new(string name = "ddr_mc_mixed_seq");
    super.new(name);
    refused = 0; narrow = 0; fixed = 0; wrap = 0;
    reason_turn = $urandom_range(2 * REASONS - 1); form_turn = $urandom_range(FORMS - 1);
  endfunction

  protected virtual function void choose(axi4_mgr_item t);
    super.choose(t);
    if ($urandom_range(7) == 0) begin refuse_as(t, reason_turn % REASONS, 1'(reason_turn / REASONS)); reason_turn = (reason_turn + 1) % (2 * REASONS); end
    else if ($urandom_range(3) == 0) begin give_form(t, form_turn); form_turn = (form_turn + 1) % FORMS; end
  endfunction

  // Two directions, three starts and six lengths
  protected function void give_form(axi4_mgr_item t, int form);
    bit          write = 1'(form % 2);
    int          start = form / 2 % 3;
    int unsigned beats = length_of(form / 6), room;
    addr_t       addr = t.at.addr & ~addr_t'(patch_bytes - 1);
    addr |= addr_t'($urandom_range(patch_bytes / 16 - 1)) << 4;                // a line, and the burst has to fit behind it
    room = (patch_bytes - int'(addr & addr_t'(patch_bytes - 1))) / BYTES - 1;
    if (beats > room) addr -= addr_t'((beats - room + 1) / 2) << 4;
    case (start)
      1: addr |= 8;                                                            // the upper half of the line
      2: addr |= addr_t'($urandom_range(1)) << 3 | addr_t'($urandom_range(7, 1));
      default: ;
    endcase
    t.set(write, t.at.id, addr, beats);
    if (write) t.choose_data(chance(with_holes) ? $urandom_range(100, 1) : 0);
    served_forms[form]++;
  endfunction

  protected function int unsigned length_of(int class_);
    case (class_)
      0: return 1;
      1: return 2;
      2: return $urandom_range(15, 3);
      3: return 16;
      4: return $urandom_range(255, 17);
      default: return 256;
    endcase
  endfunction

  // 0 to 2: the size, 3: FIXED, 4: WRAP, 5: an address outside the memory, 6: such an address and a size
  protected function void refuse_as(axi4_mgr_item t, int reason, bit write);
    addr_t       addr = t.at.addr;
    int unsigned beats = $urandom_range(3) == 0 ? $urandom_range(256, 17) : $urandom_range(16, 1), size = 3, room;
    bit [1:0]    burst = INCR;
    case (reason)
      0, 1, 2: size = reason;
      3: begin burst = FIXED; if (beats > 16) beats = 16; end
      4: begin burst = WRAP; beats = beats > 8 ? 16 : beats > 4 ? 8 : beats > 2 ? 4 : 2; addr &= ~addr_t'(7); end
      5: addr = outside(addr);
      default: begin addr = outside(addr); size = $urandom_range(2); end
    endcase
    // An INCR burst stays in its page of 4 KiB
    room = (4096 - int'(addr & addr_t'(4095) & ~addr_t'((1 << size) - 1))) >> size;
    if (burst == INCR && beats > room) beats = room;
    t.set(write, t.at.id, addr, beats, size, burst);
    if (write) t.choose_data(chance(with_holes) ? $urandom_range(100, 1) : 0);
    refused_forms[write][reason]++;
  endfunction

  protected function addr_t outside(addr_t addr);
    return addr | addr_t'($urandom_range((1 << (4 - map_rows)) - 1, 1)) << (28 + map_rows);
  endfunction
endclass

// RND-01, on the DRAM of section 5.3: 1 GiB, and the tREFI of its speed. The seed chooses the speed, the map, MAX_PASS, POSTPONE and the stalls.
// Each of the three parts of t_random has another map. Software disables the block at least while eight bursts are outstanding, while a
// refresh is due, and while the block is idle, and at random.
class t_random_device extends t_random;
  protected ddr_mc_follow    ports;
  protected ddr_mc_mixed_seq parts[$];
  protected bit              loaded, owing;            // a disable has met these states
  protected int              first_bank;
  protected int unsigned     most_rows = 3, most_banks = 3;    // patches of 4 KiB in one part. Each is written in full first

  localparam string LOADED = "a disable came with eight bursts outstanding", OWING = "a disable came while a refresh was due", IDLE = "a disable came while the block was idle";

  `uvm_component_utils(t_random_device)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ports = new;
  endfunction

  virtual function void choose();
    super.choose();
    settings.map_rows = 2; settings.trefi = -1;
    bursts = 1000; refused_part = 0;
    ddr_mc_traffic_seq::type_id::set_type_override(ddr_mc_mixed_seq::get_type());
  endfunction

  virtual task run_phase(uvm_phase phase);
    fork
      forever begin
        @(cfg.probe.cb);
        ports.step(cfg.probe.cb.now);
        if (cfg.probe.cb.now.rst_n === 1'b1) look(cfg.probe.cb.now);
      end
    join_none
    super.run_phase(phase);
  endtask

  // The access that clears CTRL.ENABLE, and what it meets
  protected function void look(ddr_mc_ports_t p);
    int open_bursts = ports.outstanding[0] + ports.outstanding[1];
    if (!(p.psel && p.penable && p.pready && !p.pslverr && p.pwrite && p.paddr == R_CTRL && !p.pwdata[0] && ports.enabled)) return;
    loaded |= open_bursts >= 8; owing |= ports.owed() > 0;
    goals.hit(LOADED, loaded); goals.hit(OWING, owing); goals.hit(IDLE, open_bursts == 0 && env.scoreboard.all_served());
  endfunction

  // 4 KiB in each patch, so that the longest burst fits
  protected virtual function void shape(ddr_mc_traffic_seq traffic);
    ddr_mc_mixed_seq mixed;
    if (parts.size() == 0) first_bank = $urandom_range(3);
    if (!$cast(mixed, traffic)) `uvm_fatal("OVERRIDE", "the traffic is no ddr_mc_mixed_seq")
    mixed.map_rows = 2'(settings.map_rows);
    mixed.count = (bursts + 2) / 3; mixed.longs = 0;
    mixed.patches.delete(); mixed.patch_bytes = 4096;
    mixed.spread(settings.map_rows, $urandom_range(most_rows, 1), $urandom_range(most_banks, 1));
    // spread() begins at the bank 0. Here each part begins one further, so that no bank is left out
    foreach (mixed.patches[n]) mixed.patches[n] ^= addr_t'((first_bank + parts.size()) % 4) << 12;
    if (parts.size() > 0) begin mixed.reason_turn = parts[$].reason_turn; mixed.form_turn = parts[$].form_turn; end
    parts.push_back(mixed);
  endfunction

  protected virtual task something_of_software();
    if (loaded && owing) begin super.something_of_software(); return; end
    control.get(1);
    for (int n = 0; n < 2000; n++) begin
      if (!loaded ? ports.outstanding[0] + ports.outstanding[1] >= 8 : ports.owed() > 0) begin
        disable_block();
        clk_rst.wait_cycles($urandom_range(200));
        resume_block();
        break;
      end
      clk_rst.wait_cycles(1);
    end
    control.put(1);
  endtask

  virtual task body();
    goals.need(LOADED); goals.need(OWING); goals.need(IDLE); goals.need("each reason for a refusal came in both directions"); goals.need("each length came with each start in both directions");
    random_parts();
    idle_disable();
    forms();
  endtask

  // The start of the DRAM and the three parts of t_random
  protected task random_parts();
    super.body();
  endtask

  // The block is idle, its debt is 0, and it still works after that
  protected task idle_disable();
    ddr_mc_list_seq after = ddr_mc_list_seq::type_id::create("after");
    wait_served();
    clk_rst.wait_cycles(200);
    disable_block();
    resume_block();
    foreach (parts[$].patches[n]) void'(after.add(1'b0, n, parts[$].patches[n], 16));
    run_axi(after);
    wait_served();
  endtask

  protected function void forms();
    bit refused_all = 1'b1, served_all = 1'b1;
    int count[2][ddr_mc_mixed_seq::REASONS], served[ddr_mc_mixed_seq::FORMS], total = 0;
    foreach (parts[n]) begin
      foreach (count[d, r]) count[d][r] += parts[n].refused_forms[d][r];
      foreach (served[f]) served[f] += parts[n].served_forms[f];
      total += parts[n].sent.size();
    end
    foreach (count[d, r]) refused_all &= count[d][r] > 0;
    foreach (served[f]) served_all &= served[f] > 0;
    goals.hit("each reason for a refusal came in both directions", refused_all);
    goals.hit("each length came with each start in both directions", served_all);
    `uvm_info("MIXED", $sformatf("%0d bursts after the first content, %0d refused, %0d cycles", total, env.scoreboard.refused_bursts, ports.cycle), UVM_LOW)
  endfunction
endclass

// RND-01 on a synthetic model: the three sizes in one run, each with a tREFI of another length, all of them below that of the device. The checkers
// at the pins get the same tREFI. Each size begins with a reset and a start of the DRAM. There are 540 bursts in all.
class t_random_sizes extends t_random_device;
  `uvm_component_utils(t_random_sizes)

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  virtual function void choose();
    super.choose();
    bursts = 180; most_rows = 2; most_banks = 2;       // for each of the three sizes
    settings.trefi = 200;                              // body() gives each size its own
  endfunction

  virtual task body();
    int sizes[3] = '{0, 1, 2}, intervals[3] = '{$urandom_range(300, 200), $urandom_range(700, 301), $urandom_range(1200, 701)};
    goals.need(LOADED); goals.need(OWING); goals.need(IDLE); goals.need("each reason for a refusal came in both directions"); goals.need("each length came with each start in both directions");
    sizes.shuffle(); intervals.shuffle();
    foreach (sizes[n]) begin
      if (n > 0) reset_block(2);
      settings.map_rows = sizes[n]; settings.trefi = intervals[n];
      set_rules();
      account.interval = settings.trefi;
      random_parts();
      idle_disable();
    end
    forms();
  endtask
endclass
