// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Compares every cycle at the ports of the block with the specification. It gets the ports of each cycle from
// ddr_mc_sampler and works on the cycle that is AHEAD cycles old, because the specification lets some registers change a
// few cycles before the command that they count. The cycle numbers in its messages are those of the interfaces.
//
// Data. Each burst that the block serves is cut into requests (section 5.5). A READ or WRITE at the PHY interface serves the
// oldest request to its line that waits, so the commands to one line show the order of its requests, and with it the value
// that each read must return. ddr_mc_order says whether these orders of all lines and the handshakes on AXI fit into one.
//
// What it leaves to others: the rules of AXI and APB (the assertions of the interfaces), the distances between commands,
// the slots with data and the time of a refresh (ddr_rules), and what the DRAM makes of a command (ddr_dram).

// One line of one burst
class ddr_mc_request;
  bit         write;
  int         number;              // in the order of its direction, from 0
  place_t     place;
  bit         waits;               // a write waits from its last beat on (section 1.4)
  bit         served;
  int         served_cycle;
  bit [127:0] data;                // of a write what it brings, of a read what it must return
  bit [15:0]  bytes;               // of a write those with a strobe, of a read those whose value is known
endclass

class ddr_mc_burst;
  bit            write, refused;
  bit [1:0]      resp;             // the one that it has to get
  burst_t        at;
  int            address_cycle, last_cycle = -1;       // the handshakes of the address and of the last beat of data
  int            beats;            // beats of data so far
  ddr_mc_request requests[$];
  bit            told;             // that it takes too long

  function string name();
    return $sformatf("the %0s with ID %0d at %h and %0d beats, taken in cycle %0d", write ? "write" : "read", at.id, at.addr, int'(at.len) + 1, address_cycle);
  endfunction
endclass

class ddr_mc_scoreboard extends uvm_component;
  localparam int AHEAD = 4;        // cycles that the check looks ahead
  localparam int BUSY_FALLS = 4;   // STATUS.BUSY becomes 0 within so many cycles (section 5.1)
  localparam int COUNT_NEAR = 3;   // the first cycle with a new count is at most so many before or after the command (section 5.10)

  uvm_analysis_imp #(ddr_mc_ports_t, ddr_mc_scoreboard) analysis_export;

  // The counts of the line SCOREBOARD. A burst counts as expected when the block takes its address
  int unsigned expected, completed, extra, missing, duplicate, dropped;
  int unsigned refused_bursts, most_reads, most_writes, commands[ddr_pkg::command_e];
  int unsigned passes_seen[int];   // how often a request was passed so many times
  int unsigned posted_reads;       // reads of a line whose write has its answer, but not its command
  int unsigned most_owed;          // the greatest refresh debt that was certain
  int unsigned paid_at_an_end;     // REFRESH commands within 3 cycles after the end of an interval that left a debt open. Their unit
                                   // may have retired at the edge at which the next one came
  int unsigned software_refreshes; // those of `commands` that software sent
  int unsigned burst_deadline = 20000;     // cycles from the address of a burst to its end. No limit of the specification: it
                                   // finds a burst that starves while others go on, which a limit on silence cannot see

  // The registers, as the accesses on APB have left them
  bit [31:0]   stored[bit [11:0]];

  // Cycles. `cycle` is the one that step() works on
  protected ddr_mc_ports_t ring[16];
  protected int            taken, cycle;
  protected ddr_mc_ports_t s;                          // the ports in `cycle`
  protected bit            started, after_reset;

  // Bursts and requests
  protected ddr_mc_burst   reads[$], writes[$];        // outstanding ones, in the order of their addresses
  protected ddr_mc_burst   need_data[$];               // writes whose data is not complete
  protected ddr_mc_request read_queue[$], write_queue[$];             // not served yet, or behind one that is not
  protected ddr_mc_request waiting[bit [26:0]][$];     // by direction and place
  protected int            row_waits[bit [18:0]], bank_waits[8];      // requests that wait, by bank and row
  protected int            unserved;
  protected ddr_mc_passes  order;                      // the order of all requests, and how often each is passed
  protected int            answered_writes, finished_reads;           // the greatest request number of such bursts, plus 1

  // The DRAM as the commands leave it
  typedef struct packed {
    bit [127:0] data;
    bit [15:0]  known;
    int         last_read, last_write;                 // the numbers of the last requests served there, or -1
  } line_t;
  typedef struct packed {
    int         slot;                                  // the first one with data
    bit [127:0] data;
    bit [15:0]  bytes;
  } write_slots_t;
  protected line_t         lines[bit [25:0]];
  protected write_slots_t  write_slots[$];
  protected bit [7:0]      open_banks, used_banks;     // used: a READ or WRITE has come since the ACTIVATE
  protected bit [15:0]     open_row[8];
  protected bit            closed_unused, closed_early;               // a PRECHARGE for a REFRESH, which has to be the next command

  // Enable, busy, commands of software
  protected bit            draining;                   // CTRL.ENABLE is 0 again, and the work is not known to have ended
  protected int            drain_from, disabled_at, pins_at;
  protected bit [31:0]     old_pins;
  protected int            last_reason;                // the last cycle in which something may have kept STATUS.BUSY at 1
  protected bit            busy_must, busy_may, was_busy;
  protected ddr_mc_int_event idle_event;
  protected int            sw_from, sw_to, sw_cycle;   // a command of software is under way, and where it stands
  protected command_t      sw_command;
  protected int            quiet_own, quiet_all;       // the slot from which on no wait of section 5.1 runs any more

  // Refresh, interrupt, log, counters
  protected ddr_mc_debt       debt;
  ddr_mc_refresh_time         refresh_time;
  protected int               next_tick, unsure_ticks;
  protected ddr_mc_interrupts interrupts;
  protected ddr_mc_error_log  error_log;
  protected ddr_mc_count      counters[4];                             // READ, WRITE, ACTIVATE, REFRESH
  protected longint           total[4];                // the commands since the reset, up to this cycle
  protected ddr_mc_cycle_count busy_cycles;

  // For the edge that ends the cycle
  protected bit     read_error, write_error;
  protected burst_t read_error_at, write_error_at;
  protected bit [1:0] read_error_resp, write_error_resp;

  `uvm_component_utils(ddr_mc_scoreboard)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    analysis_export = new("analysis_export", this);
    order = new; debt = new; refresh_time = new; interrupts = new; error_log = new; busy_cycles = new;
    foreach (counters[n]) counters[n] = new;
    forget();
  endfunction

  protected function void problem(string id, string what);
    `uvm_error(id, $sformatf("cycle %0d: %s", cycle, what))
  endfunction

  // The cycles --------------------------------------------------------------------------------------------------------

  virtual function void write(ddr_mc_ports_t t);
    ring[taken % 16] = t;
    taken++;
    if (taken > AHEAD) step(taken - 1 - AHEAD);
  endfunction

  protected function ddr_mc_ports_t ports_in(int at);
    return ring[at % 16];
  endfunction

  protected function void step(int at);
    string late;
    cycle = at;
    s = ring[at % 16];
    if (after_reset) check_reset_state();
    if (s.rst_n !== 1'b1) begin
      if (!after_reset) forget();
      started = 1'b1; after_reset = 1'b1;
      return;
    end
    after_reset = 1'b0;
    if (!started) return;          // before the first reset nothing is specified (section 3)
    check_known();
    read_error = 1'b0; write_error = 1'b0;
    judge_status();
    check_pins();
    check_ready();
    check_deadline(reads); check_deadline(writes);
    if (s.arvalid === 1'b1 && s.arready === 1'b1) take_address(1'b0, '{s.arid, s.araddr, s.arlen, s.arsize, s.arburst});
    if (s.awvalid === 1'b1 && s.awready === 1'b1) take_address(1'b1, '{s.awid, s.awaddr, s.awlen, s.awsize, s.awburst});
    if (s.wvalid === 1'b1 && s.wready === 1'b1) take_write_data();
    if (s.rvalid === 1'b1) check_read_data();
    if (s.bvalid === 1'b1) check_response();
    if (debt.least() > most_owed) most_owed = debt.least();
    refresh_time.step(cycle, debt.least() > int'(stored[R_REFRESH][18:16]), debt.least() > 0, waiting.num() > 0);
    for (int phase = 0; phase < 4; phase++) if (s.phy_cs_n[phase] !== 1'b1) take_command(phase);
    late = refresh_time.missing(cycle);
    if (late != "") problem("SCB_REFRESH_TIME", {"no REFRESH in 40 cycles, and ", late});
    if (write_slots.size() > 0) check_write_slots();
    if (s.phy_reset_n === 1'b0 && lines.num() > 0) lines.delete();
    check_apb();                   // last: a write takes effect at the edge that ends the cycle
  endfunction

  // After a reset nothing of the time before it counts (section 3).
  protected function void forget();
    dropped += reads.size() + writes.size();
    foreach (reads[n]) expected--;
    foreach (writes[n]) expected--;
    reads.delete(); writes.delete(); need_data.delete(); read_queue.delete(); write_queue.delete(); waiting.delete(); row_waits.delete();
    foreach (bank_waits[b]) bank_waits[b] = 0;
    unserved = 0; order.clear(); answered_writes = 0; finished_reads = 0;
    lines.delete(); write_slots.delete(); open_banks = '0; used_banks = '0; closed_unused = 1'b0; closed_early = 1'b0;
    draining = 1'b0; drain_from = -1; disabled_at = -10; pins_at = -10; old_pins = '0;
    last_reason = -10; busy_must = 1'b0; busy_may = 1'b0; was_busy = 1'b0; idle_event = null;
    sw_from = -1; sw_to = -2; sw_cycle = -1; quiet_own = 0; quiet_all = 0;
    debt.clear(); refresh_time.clear(); next_tick = -1; unsure_ticks = 0; interrupts.clear(); error_log.clear();
    foreach (counters[n]) begin total[n] = 0; counters[n].reset(); end
    busy_cycles.clear();
    stored.delete();
    for (int offset = 0; offset < 'h68; offset += 4) stored[12'(offset)] = reset_value(12'(offset));
  endfunction

  protected function bit enabled();
    return stored[R_CTRL][0];
  endfunction

  // Outputs in general --------------------------------------------------------------------------------------------------

  protected function void check_known();
    if ($isunknown({s.arready, s.awready, s.wready, s.rvalid, s.bvalid, s.pready, s.irq, s.pslverr, s.phy_reset_n, s.phy_cke, s.phy_cs_n,
                    s.phy_wrdata_en, s.phy_rddata_en}))
      problem("SCB_UNKNOWN", {"X or Z: ", outputs()});
  endfunction

  // The outputs that section 3 names
  protected function string outputs();
    return {$sformatf("arready %b awready %b wready %b rvalid %b bvalid %b ", s.arready, s.awready, s.wready, s.rvalid, s.bvalid),
            $sformatf("irq %b pslverr %b prdata %h pready %b ", s.irq, s.pslverr, s.prdata, s.pready),
            $sformatf("phy_reset_n %b phy_cke %b phy_cs_n %b phy_wrdata_en %b phy_rddata_en %b", s.phy_reset_n, s.phy_cke, s.phy_cs_n, s.phy_wrdata_en, s.phy_rddata_en)};
  endfunction

  protected function void check_reset_state();
    if ({s.arready, s.awready, s.wready, s.rvalid, s.bvalid, s.irq, s.pslverr, s.phy_reset_n, s.phy_cke, s.phy_wrdata_en, s.phy_rddata_en, s.prdata} !== '0 ||
        s.pready !== 1'b1 || s.phy_cs_n !== 4'hf)
      problem("SCB_RESET", {"after a reset: ", outputs()});
  endfunction

  // phy_reset_n and phy_cke follow PINS from the second cycle after the edge of the write at the latest (section 5.2).
  protected function void check_pins();
    logic [1:0] pins = {s.phy_cke, s.phy_reset_n};
    if (pins === stored[R_PINS][1:0]) return;
    if (cycle == pins_at + 1 && pins === old_pins[1:0]) return;
    problem("SCB_PINS", $sformatf("phy_cke and phy_reset_n are %b, and PINS has %b since the edge of cycle %0d", pins, stored[R_PINS][1:0], pins_at));
  endfunction

  // AXI4 ------------------------------------------------------------------------------------------------------------------

  // The bursts in `reads` and `writes` are the outstanding ones of this cycle: nothing of it has been taken yet.
  protected function void check_ready();
    bit may_take = enabled() || cycle == disabled_at + 1;
    if (s.arready === 1'b1) begin
      if (!may_take) problem("SCB_READY", "ARREADY is 1 while the block is not enabled");
      if (reads.size() >= 8) problem("SCB_READY", "ARREADY is 1 with 8 read bursts outstanding");
    end
    if (s.awready === 1'b1) begin
      if (!may_take) problem("SCB_READY", "AWREADY is 1 while the block is not enabled");
      if (writes.size() >= 8) problem("SCB_READY", "AWREADY is 1 with 8 write bursts outstanding");
    end
    if (s.wready === 1'b1 && need_data.size() == 0) problem("SCB_READY", "WREADY is 1 and the block has taken no address for the next beat");
  endfunction

  protected function void check_deadline(ref ddr_mc_burst bursts[$]);
    if (bursts.size() == 0 || bursts[0].told || cycle - bursts[0].address_cycle <= burst_deadline) return;
    bursts[0].told = 1'b1;
    problem("SCB_DEADLINE", $sformatf("%s has not ended after %0d cycles", bursts[0].name(), burst_deadline));
  endfunction

  protected function void take_address(bit write, burst_t at);
    ddr_mc_burst b = new;
    bit inside_it = inside_memory(stored[R_MAP][5:4], at.addr);
    b.write = write; b.at = at; b.address_cycle = cycle;
    b.refused = at.burst != INCR || at.size != 3'd3 || !inside_it;
    b.resp = !inside_it ? DECERR : b.refused ? SLVERR : OKAY;
    expected++;
    if (b.refused) begin
      refused_bursts++;
      if (write) begin write_error = 1'b1; write_error_at = at; write_error_resp = b.resp; end
      else begin read_error = 1'b1; read_error_at = at; read_error_resp = b.resp; end
      void'(interrupts.add(ddr_mc_interrupts::AXI_ERR, cycle + 1, cycle + 2));
    end else begin
      bit [27:0] first = at.addr[31:4], last = 28'((at.addr[31:3] + 29'(at.len)) >> 1);
      for (bit [27:0] line = first; line <= last; line++) begin
        ddr_mc_request r = new;
        r.write = write;
        r.place = place_of(stored[R_MAP][1:0], {line, 4'h0});
        // Section 5.5: a write stands before a read whose address comes after its response
        // ... and a read before a write whose address comes after its last beat
        r.number = write ? order.add_write(finished_reads) : order.add_read(answered_writes);
        if (write) write_queue.push_back(r);
        else begin
          read_queue.push_back(r);
          start_waiting(r);
          foreach (write_queue[n]) if (write_queue[n].number < answered_writes && !write_queue[n].served && write_queue[n].place == r.place) begin posted_reads++; break; end
        end
        unserved++;
        b.requests.push_back(r);
      end
    end
    if (write) begin writes.push_back(b); need_data.push_back(b); end else reads.push_back(b);
    if (reads.size() > most_reads) most_reads = reads.size();
    if (writes.size() > most_writes) most_writes = writes.size();
  endfunction

  protected function void start_waiting(ddr_mc_request r);
    bit [2:0] bank = {r.place.group, r.place.bank};
    r.waits = 1'b1;
    waiting[{r.write, r.place}].push_back(r);
    if (row_waits.exists({bank, r.place.row})) row_waits[{bank, r.place.row}]++; else row_waits[{bank, r.place.row}] = 1;
    bank_waits[bank]++;
  endfunction

  // The request and the half of its line that belong to a beat
  protected function int half_of(ddr_mc_burst b, int beat);
    return int'(b.at.addr[3]) + beat;
  endfunction

  protected function void take_write_data();
    ddr_mc_burst   b;
    ddr_mc_request r;
    int            half;
    if (need_data.size() == 0) return;                 // check_ready() has reported it
    b = need_data[0];
    if (!b.refused) begin
      half = half_of(b, b.beats);
      r = b.requests[half / 2];
      for (int k = 0; k < 8; k++)
        if (s.wstrb[k] === 1'b1) begin
          r.data[64*(half % 2) + 8*k +: 8] = s.wdata[8*k +: 8];
          r.bytes[8*(half % 2) + k] = 1'b1;
        end
      if (half % 2 == 1 || b.beats == int'(b.at.len)) start_waiting(r);
    end
    b.beats++;
    if (b.beats > int'(b.at.len)) begin b.last_cycle = cycle; void'(need_data.pop_front()); end
  endfunction

  // The oldest burst with this ID, or -1
  protected function int oldest(ref ddr_mc_burst bursts[$], input logic [3:0] id);
    foreach (bursts[n]) if (bursts[n].at.id === id) return n;
    return -1;
  endfunction

  protected function void check_read_data();
    int            n = oldest(reads, s.rid), half;
    ddr_mc_burst   b;
    ddr_mc_request r;
    if (n < 0 || reads[n].address_cycle == cycle) begin
      if (s.rready === 1'b1) begin extra++; problem("SCB_STRAY", $sformatf("a beat with RID %h, for which no read waits", s.rid)); end
      return;
    end
    if (s.rready !== 1'b1) return;
    b = reads[n];
    if (s.rresp !== b.resp) problem("SCB_RESP", $sformatf("RRESP is %b and not %b, beat %0d of %s", s.rresp, b.resp, b.beats, b.name()));
    if (s.rlast !== (b.beats == int'(b.at.len))) problem("SCB_LAST", $sformatf("RLAST is %b, beat %0d of %s", s.rlast, b.beats, b.name()));
    if (b.refused) begin
      if (s.rdata !== 64'h0) problem("SCB_DATA", $sformatf("RDATA is %h and not 0, beat %0d of %s", s.rdata, b.beats, b.name()));
    end else begin
      half = half_of(b, b.beats);
      r = b.requests[half / 2];
      if (!r.served || r.served_cycle >= cycle) problem("SCB_EARLY", $sformatf("beat %0d comes before the READ of its line, %s", b.beats, b.name()));
      else
        for (int k = 0; k < 8; k++)
          if (r.bytes[8*(half % 2) + k] && s.rdata[8*k +: 8] !== r.data[64*(half % 2) + 8*k +: 8]) begin
            problem("SCB_DATA", $sformatf("RDATA is %h and not %h in the bytes %b, beat %0d of %s, READ in cycle %0d", s.rdata, r.data[64*(half % 2) +: 64], r.bytes[8*(half % 2) +: 8],
              b.beats, b.name(), r.served_cycle));
            break;
          end
    end
    b.beats++;
    if (b.beats > int'(b.at.len)) begin
      reads.delete(n);
      completed++;
      if (b.requests.size() > 0 && b.requests[$].number + 1 > finished_reads) finished_reads = b.requests[$].number + 1;
    end
  endfunction

  protected function void check_response();
    int          n = oldest(writes, s.bid);
    ddr_mc_burst b;
    if (n < 0 || writes[n].last_cycle < 0 || writes[n].last_cycle >= cycle) begin
      // BVALID alone is wrong here. One message for each response is enough
      if (s.bready === 1'b1) begin extra++; problem("SCB_STRAY", $sformatf("BVALID with BID %h, and no write with all its data taken before waits for it", s.bid)); end
      return;
    end
    if (s.bready !== 1'b1) return;
    b = writes[n];
    if (s.bresp !== b.resp) problem("SCB_RESP", $sformatf("BRESP is %b and not %b, %s", s.bresp, b.resp, b.name()));
    writes.delete(n);
    completed++;
    if (b.requests.size() > 0 && b.requests[$].number + 1 > answered_writes) answered_writes = b.requests[$].number + 1;
  endfunction

  // Commands at the PHY interface ----------------------------------------------------------------------------------------

  protected function void take_command(int phase);
    command_t    c = command_in(s, phase);
    int          slot = 4 * cycle + phase;
    bit [2:0]    bank = {c.group, c.bank};
    bit [16:0]   row_bits = (17'h1 << (14 + int'(stored[R_MAP][5:4]))) - 17'h1;
    if (commands.exists(c.kind)) commands[c.kind]++; else commands[c.kind] = 1;
    case (c.kind)
      ddr_pkg::READ:     total[0]++;
      ddr_pkg::WRITE:    total[1]++;
      ddr_pkg::ACTIVATE: total[2]++;
      ddr_pkg::REFRESH:  total[3]++;
      default: ;
    endcase
    if (cycle == sw_cycle && phase == 0) begin
      if (c.kind == ddr_pkg::REFRESH) software_refreshes++;
      software_command(c, slot);
      return;
    end
    if (c.kind == ddr_pkg::NONE) begin
      problem("SCB_COMMAND", $sformatf("no command of section 2.4 in phase %0d: act_n %b bg %b ba %b a %h", phase, s.phy_act_n[phase], s.phy_bg[phase],
        s.phy_ba[2*phase +: 2], s.phy_a[17*phase +: 17]));
      return;
    end
    if (!enabled() && !draining) begin
      extra++;
      problem("SCB_COMMAND", $sformatf("%0s in phase %0d while the block is disabled and idle", c.kind.name(), phase));
      return;
    end
    if ((closed_unused || closed_early) && !(c.kind inside {ddr_pkg::PRECHARGE, ddr_pkg::PRECHARGE_ALL})) begin
      if (c.kind != ddr_pkg::REFRESH)
        problem("SCB_REASON", $sformatf("%0s in phase %0d. The PRECHARGE before it %0s, and no REFRESH came after it", c.kind.name(), phase,
          closed_unused ? "closed a row without a READ or WRITE" : "had no request for another row"));
      closed_unused = 1'b0; closed_early = 1'b0;
    end
    if (c.kind inside {ddr_pkg::ACTIVATE, ddr_pkg::READ, ddr_pkg::WRITE} && refresh_time.too_late_to_serve(cycle))
      problem("SCB_URGENT", $sformatf("%0s in phase %0d, and an urgent refresh waits", c.kind.name(), phase));
    case (c.kind)
      ddr_pkg::ACTIVATE: begin
        bit [15:0] row = c.a[15:0];
        if ((c.a & ~row_bits) != 0) problem("SCB_COMMAND", $sformatf("ACTIVATE with the row %h, which the memory does not have", row));
        if (open_banks[bank]) problem("SCB_BANK", $sformatf("ACTIVATE in phase %0d for bank %0d, which has the row %h open", phase, bank, open_row[bank]));
        if (!row_waits.exists({bank, row}))
          problem("SCB_REASON", $sformatf("ACTIVATE in phase %0d for the row %h of bank %0d, and no request waits for it", phase, row, bank));
        open_banks[bank] = 1'b1; used_banks[bank] = 1'b0; open_row[bank] = row;
        later(slot + int'(stored[R_TIM1][6:0]));
      end
      ddr_pkg::READ, ddr_pkg::WRITE:
        if (!open_banks[bank]) begin extra++; problem("SCB_BANK", $sformatf("%0s in phase %0d for bank %0d, which is closed", c.kind.name(), phase, bank)); end
        else begin
          used_banks[bank] = 1'b1;
          serve(c.kind == ddr_pkg::WRITE, '{open_row[bank], c.group, c.bank, c.a[9:3]}, slot);
        end
      ddr_pkg::PRECHARGE:     close_banks(8'h1 << bank, slot);
      ddr_pkg::PRECHARGE_ALL: close_banks(8'hff, slot);
      ddr_pkg::REFRESH: begin
        string late = refresh_time.refresh(slot, int'(stored[R_TIM1][25:16]));
        if (late != "") problem("SCB_REFRESH_TIME", $sformatf("the REFRESH in phase %0d comes after more than 40 cycles: %s", phase, late));
        if (open_banks != 0) problem("SCB_BANK", $sformatf("REFRESH in phase %0d with the open banks %b", phase, open_banks));
        later(slot + int'(stored[R_TIM1][25:16]));
        if (cycle - (next_tick - int'(stored[R_REFRESH][12:0])) <= 3 && debt.least() > 0) paid_at_an_end++;
      end
      default: problem("SCB_COMMAND", $sformatf("%0s in phase %0d, which only software sends", c.kind.name(), phase));
    endcase
  endfunction

  protected function void later(int slot, bit own = 1'b1);
    if (own && slot > quiet_own) quiet_own = slot;
    if (slot > quiet_all) quiet_all = slot;
  endfunction

  // A PRECHARGE needs a reason (section 5.6): a request for another row, the end of the work, or a REFRESH. If it is the last one,
  // the REFRESH has to be the next command of the block, also after a disable (5.6#9). A REFRESH of software is none of the block.
  protected function void close_banks(bit [7:0] banks, int slot);
    bit the_end = draining && unserved == 0;
    for (int b = 0; b < 8; b++)
      if (banks[b] && open_banks[b]) begin
        int same_row = row_waits.exists({3'(b), open_row[b]}) ? row_waits[{3'(b), open_row[b]}] : 0;
        if (!the_end && bank_waits[b] <= same_row) closed_early = 1'b1;
        if (!used_banks[b]) closed_unused = 1'b1;
        later(slot + int'(stored[R_TIM0][12:8]));
      end
    open_banks &= ~banks;
  endfunction

  protected function void serve(bit write, place_t place, int slot);
    bit [26:0]     key = {write, place};
    bit [18:0]     row = {place.group, place.bank, place.row};
    ddr_mc_request r;
    line_t         line;
    bit            no_order;
    string         what = $sformatf("%0s in phase %0d, group %0d bank %0d row %h column %h", write ? "WRITE" : "READ", slot % 4, place.group, place.bank,
                                    place.row, {place.column, 3'b000});
    if (lines.exists(place)) line = lines[place];
    else begin line = '0; line.last_read = -1; line.last_write = -1; end
    if (!waiting.exists(key)) begin
      foreach (write_queue[n])
        if (write && write_queue[n].place == place && !write_queue[n].waits) begin
          problem("SCB_EARLY", {what, " comes before the last beat of its request"});
          return;
        end
      if (write ? line.last_write >= 0 : line.last_read >= 0) begin duplicate++; problem("SCB_DUPLICATE", {what, ". The requests to this line have had their commands"}); end
      else begin extra++; problem("SCB_COMMAND_STRAY", {what, ", and no request to this line waits"}); end
      return;
    end
    r = waiting[key].pop_front();
    if (waiting[key].size() == 0) waiting.delete(key);
    row_waits[row]--;
    if (row_waits[row] == 0) row_waits.delete(row);
    bank_waits[{place.group, place.bank}]--;
    unserved--;
    r.served = 1'b1; r.served_cycle = cycle;

    if (write) begin
      write_slots_t w;
      if (line.last_read >= 0) begin
        if (!order.fact(1'b0, r.number, line.last_read)) problem("SCB_ORDER", {what, " comes after a READ that has to see it (section 5.5)"});
        no_order = order.no_order;
      end
      for (int k = 0; k < 16; k++) if (r.bytes[k]) begin line.data[8*k +: 8] = r.data[8*k +: 8]; line.known[k] = 1'b1; end
      line.last_write = r.number;
      w.slot = slot + int'(stored[R_LAT][12:8]); w.data = r.data; w.bytes = r.bytes;
      write_slots.push_back(w);
    end else begin
      if (line.last_write >= 0) begin
        if (!order.fact(1'b1, line.last_write, r.number)) problem("SCB_ORDER", {what, " comes after a WRITE that it must not see (section 5.5)"});
        no_order = order.no_order;
      end
      r.data = line.data; r.bytes = line.known;
      line.last_read = r.number;
    end
    lines[place] = line;
    count_passes(r, what, no_order);
    while (read_queue.size() > 0 && read_queue[0].served) void'(read_queue.pop_front());
    while (write_queue.size() > 0 && write_queue[0].served) void'(write_queue.pop_front());
  endfunction

  // A directed test may single out the next request to one place in one direction, including a read with no writes waiting.
  protected bit watch_request, watch_write;
  protected place_t watched;
  int watched_passes;

  function void watch_passes(bit write, place_t place);
    watch_request = 1'b1; watch_write = write; watched = place; watched_passes = -1;
  endfunction

  // Section 5.6, after what this command says about the order. `no_order`: this alone leaves no order that keeps MAX_PASS
  protected function void count_passes(ddr_mc_request r, string what, bit no_order);
    int limit = int'(stored[R_SCHED][7:0]);
    order.serve(r.write, r.number, limit);
    foreach (order.too_often[n]) begin
      place_t p = place_of_request(r.write, order.too_often[n]);
      problem("SCB_PASS", $sformatf("%s goes before the %0s request %0d to group %0d bank %0d row %h, which has been passed %0d times already", what, r.write ? "write" : "read",
        order.too_often[n], p.group, p.bank, p.row, limit));
    end
    if (no_order || order.no_order)
      problem("SCB_PASS", $sformatf("%s. In each order that section 5.5 allows, a request has now been passed more often than %0d times", what, limit));
    if (watch_request && r.write == watch_write && r.place == watched) begin
      watched_passes = order.certain;
      watch_request = 1'b0;
    end
    if (passes_seen.exists(order.certain)) passes_seen[order.certain]++; else passes_seen[order.certain] = 1;
  endfunction

  protected function place_t place_of_request(bit write, int number);
    if (write) begin foreach (write_queue[n]) if (write_queue[n].number == number) return write_queue[n].place; end
    else foreach (read_queue[n]) if (read_queue[n].number == number) return read_queue[n].place;
    return '0;
  endfunction

  // The bytes of a WRITE and their mask (section 2.4). ddr_rules checks which slots have data.
  protected function void check_write_slots();
    foreach (write_slots[n]) begin
      write_slots_t w = write_slots[n];
      for (int phase = 0; phase < 4; phase++) begin
        int part = 4 * cycle + phase - w.slot;
        if (part < 0 || part > 3) continue;
        for (int k = 0; k < 4; k++) begin
          logic keep = s.phy_wrdata_mask[4*phase + k];
          if (keep !== !w.bytes[4*part + k] || (w.bytes[4*part + k] && s.phy_wrdata[32*phase + 8*k +: 8] !== w.data[32*part + 8*k +: 8])) begin
            problem("SCB_WRDATA", $sformatf("phase %0d has %h with the mask %b, and the bytes %0d to %0d of the line are %h with the strobes %b", phase, s.phy_wrdata[32*phase +: 32],
              s.phy_wrdata_mask[4*phase +: 4], 4 * part, 4 * part + 3, w.data[32*part +: 32], w.bytes[4*part +: 4]));
            break;
          end
        end
      end
    end
    while (write_slots.size() > 0 && write_slots[0].slot + 3 < 4 * cycle + 4) void'(write_slots.pop_front());
  endfunction

  // Commands of software (section 5.2) -------------------------------------------------------------------------------------

  // A write to SW_CMD takes effect at the edge that ends this cycle. Its command stands in phase 0 of one of the next 4.
  protected function void expect_software_command(bit [31:0] value);
    static bit [2:0] code[4] = '{3'd0, 3'd1, 3'd2, 3'd6};
    bit              dropped_it = 1'b0;
    sw_command = '0;
    sw_command.a = {code[value[18:17]], value[13:0]}; sw_command.bank = value[15:14]; sw_command.group = value[16];
    sw_from = cycle + 1; sw_cycle = -1;
    for (int k = 1; k <= AHEAD; k++)
      if (ports_in(cycle + k).rst_n !== 1'b1) begin dropped_it = 1'b1; break; end      // a reset drops the command (section 3)
      else if (ports_in(cycle + k).phy_cs_n[0] !== 1'b1) begin sw_cycle = cycle + k; break; end
    if (sw_cycle < 0 && !dropped_it) problem("SCB_SW_CMD", "no command in phase 0 of the 4 cycles after a write to SW_CMD");
    sw_to = (sw_cycle < 0 ? cycle + 1 : sw_cycle) + int'(value[31:20]);
  endfunction

  protected function void software_command(command_t c, int slot);
    sw_cycle = -1;
    if ({s.phy_act_n[0], s.phy_bg[0], s.phy_ba[1:0], s.phy_a[16:0]} !== {1'b1, sw_command.group, sw_command.bank, sw_command.a})
      problem("SCB_SW_CMD", $sformatf("act_n %b bg %b ba %b a %h for a write to SW_CMD that asks for bg %b ba %b a %h", s.phy_act_n[0], s.phy_bg[0], s.phy_ba[1:0], s.phy_a[16:0],
        sw_command.group, sw_command.bank, sw_command.a));
    if (c.kind == ddr_pkg::REFRESH) later(slot + int'(stored[R_TIM1][25:16]), 1'b0);
  endfunction

  // Busy, refresh debt and interrupt ------------------------------------------------------------------------------------------

  // The ranges of STATUS, INT_STATUS and STAT_CYCLES in this cycle, before anything of it is taken
  protected function void judge_status();
    bit served = reads.size() == 0 && writes.size() == 0 && unserved == 0;
    bit reason, maybe, tick, unsure;

    // The debt. While the block ends its work it grows until all requests are served, and the edge at which it stops is open
    if (enabled() || draining) begin
      unsure = !enabled() && served;
      unsure_ticks = unsure ? unsure_ticks + 1 : 0;
      tick = cycle == next_tick;
      if (tick) next_tick += int'(stored[R_REFRESH][12:0]);
      if (unsure && unsure_ticks > BUSY_FALLS + 1) tick = 1'b0;
      if (!debt.step(cycle, tick, tick && unsure, refresh_ahead())) problem("SCB_REFRESH", "a REFRESH stands at the PHY interface, and no refresh was due");
      if (debt.became_9) void'(interrupts.add(ddr_mc_interrupts::REF_LATE, cycle, cycle + 1, !debt.became_9_for_sure));
    end

    // Busy (section 5.1). `reason` holds for sure, `maybe` in one reading of the cycle in which something begins or ends
    reason = reads.size() > 0 || writes.size() > 0 || (unserved > 0 && unserved > columns_now()) || (cycle >= sw_from && cycle <= sw_to);
    maybe = reason || unserved > 0 || (s.arvalid === 1'b1 && s.arready === 1'b1) || (s.awvalid === 1'b1 && s.awready === 1'b1);
    if (draining) begin
      bit at_work = cycle == drain_from || !served || open_banks != 0;
      if (at_work || !debt.values()[0] || 4 * cycle + 3 < quiet_own) reason = 1'b1;
      if (at_work || !debt.none() || debt.window || 4 * cycle < quiet_all) maybe = 1'b1;
    end
    if (reason || maybe) last_reason = cycle;
    busy_must = reason;
    busy_may = cycle <= last_reason + BUSY_FALLS;
    if (draining && !busy_may) draining = 1'b0;
    if (enabled()) begin was_busy = 1'b0; idle_event = null; end
    else if (busy_must) was_busy = 1'b1;
    else if (was_busy) begin
      if (idle_event == null) idle_event = interrupts.add(ddr_mc_interrupts::IDLE, cycle, int'(32'h7fff_ffff));
      if (!busy_may) not_busy_now();
    end

    interrupts.step(cycle);
    if (!interrupts.irq_seen(s.irq, stored[R_INT_ENABLE][2:0], cycle))
      problem("SCB_IRQ", $sformatf("irq is %b. INT_ENABLE is %b, and of INT_STATUS %b must be 1 and %b may be", s.irq, stored[R_INT_ENABLE][2:0],
        interrupts.must, interrupts.may));
  endfunction

  // READ and WRITE commands in this cycle. Section 1.4 leaves open whether a request still waits in the cycle of its command
  protected function int columns_now();
    columns_now = 0;
    for (int phase = 0; phase < 4; phase++) if (command_in(s, phase).kind inside {ddr_pkg::READ, ddr_pkg::WRITE}) columns_now++;
  endfunction

  // STATUS.BUSY is known to be 0 in this cycle. Its fall sets INT_STATUS.IDLE while CTRL.ENABLE is 0, at the latest one cycle after
  // the first one with BUSY at 0 (section 5.9).
  protected function void not_busy_now();
    last_reason = cycle - BUSY_FALLS - 1;
    busy_may = 1'b0;
    if (draining) begin debt.clear(); refresh_time.clear(); end
    draining = 1'b0;
    if (!was_busy) return;
    was_busy = 1'b0;
    if (idle_event == null) idle_event = interrupts.add(ddr_mc_interrupts::IDLE, cycle, cycle + 1);
    idle_event.last = cycle + 1;
    idle_event = null;
  endfunction

  // A REFRESH of the block itself, 3 cycles from now. One of software follows a write to SW_CMD by 1 to 4 cycles.
  protected function bit refresh_ahead();
    ddr_mc_ports_t then = ports_in(cycle + 3);
    if (then.phy_cs_n === 4'hf) return 1'b0;
    for (int k = 0; k < 4; k++) if (ports_in(cycle + k).rst_n !== 1'b1) return 1'b0;
    if (sw_cycle == cycle + 3) return 1'b0;
    for (int k = 0; k < 3; k++) begin
      ddr_mc_ports_t p = ports_in(cycle + k);
      if (p.psel === 1'b1 && p.penable === 1'b1 && p.pwrite === 1'b1 && p.paddr === R_SW_CMD && p.pslverr === 1'b0) return 1'b0;
    end
    for (int phase = 0; phase < 4; phase++) if (command_in(then, phase).kind == ddr_pkg::REFRESH) return 1'b1;
    return 1'b0;
  endfunction

  // Registers -------------------------------------------------------------------------------------------------------------------

  protected function void check_apb();
    bit clear_valid = 1'b0, clear_overflow = 1'b0, clear_counters = 1'b0, busy_seen = 1'b0;
    if (s.pready !== 1'b1) problem("SCB_APB", "PREADY is not 1");
    if (s.psel === 1'b1 && s.penable === 1'b1) begin
      bit [11:0] offset = s.paddr;
      bit        write = s.pwrite, sure, perhaps;
      judge_access(offset, write, s.pwdata, s.pstrb, sure, perhaps);
      if (sure ? s.pslverr !== 1'b1 : !perhaps && s.pslverr !== 1'b0)
        problem("SCB_REFUSAL", $sformatf("PSLVERR is %b for the %0s %h, data %h, PSTRB %b, with CTRL.ENABLE %b and STATUS.BUSY %0s", s.pslverr, write ? "write of" : "read of", offset, s.pwdata, s.pstrb,
          enabled(), busy_must ? "1" : busy_may ? "0 or 1" : "0"));
      if ((write || s.pslverr === 1'b1) && s.prdata !== 32'h0) problem("SCB_APB", $sformatf("PRDATA is %h in a write or in a refused read", s.prdata));
      if (s.pslverr === 1'b0 && !sure) begin
        if (!write) begin
          check_read(offset, s.prdata);
          busy_seen = offset == R_STATUS && s.prdata[0] === 1'b1;
        end else begin
          if (needs_idle(offset) || (offset == R_CTRL && s.pwdata[0] && !enabled())) not_busy_now();
          case (offset)
            R_CTRL:       change_enable(s.pwdata[0]);
            R_PINS:       begin old_pins = stored[R_PINS]; pins_at = cycle; end
            R_SW_CMD:     expect_software_command(s.pwdata);
            R_INT_STATUS: interrupts.cleared(s.pwdata[2:0], cycle);
            R_ERR_INFO:   begin clear_valid = s.pwdata[0]; clear_overflow = s.pwdata[1]; end
            R_STAT_CLEAR: clear_counters = s.pwdata[0];
            default: ;
          endcase
          if (stored_bits(offset) != 0) stored[offset] = s.pwdata & stored_bits(offset);
        end
      end
    end else if (s.pslverr !== 1'b0 || s.prdata !== 32'h0) problem("SCB_APB", $sformatf("PSLVERR is %b and PRDATA %h outside an access phase", s.pslverr, s.prdata));

    // The rest of the edge
    error_log.step(clear_valid, clear_overflow, read_error, read_error_at, read_error_resp, write_error, write_error_at, write_error_resp);
    if (busy_must || busy_seen) busy_cycles.least++;
    if (busy_may) busy_cycles.most++;
    if (clear_counters) begin
      busy_cycles.clear();
      // The clear shows in the next cycle, and a count that would show there for the first time is lost. So a command up to
      // 2 cycles before the write is gone, and one 5 cycles or more after it counts. Between them both is right
      foreach (counters[n]) counters[n].clear(counted_least(cycle + 1, n), counted_most(cycle + 1, n));
    end
  endfunction

  // The commands of one kind that the block has counted when cycle `at` begins, which is this one or the next one: those from
  // COUNT_NEAR cycles before it for sure, and up to COUNT_NEAR cycles after it perhaps
  protected function longint counted_least(int at, int n);
    counted_least = total[n];
    for (int k = at - COUNT_NEAR + 1; k <= cycle; k++) counted_least -= counted_in(k, n);
  endfunction

  protected function longint counted_most(int at, int n);
    counted_most = total[n];
    for (int k = cycle + 1; k <= at + COUNT_NEAR; k++) counted_most += counted_in(k, n);
  endfunction

  // Sections 4.1 and 4.3. `perhaps`: STATUS.BUSY decides, and it may have either value in this cycle
  protected function void judge_access(bit [11:0] offset, bit write, bit [31:0] data, bit [3:0] strb, output bit sure, output bit perhaps);
    perhaps = 1'b0;
    sure = !is_register(offset) || (write && (strb != 4'hf || !values_allowed(offset, data)));
    if (sure || !write) return;
    if (needs_idle(offset) && enabled()) sure = 1'b1;
    else if (needs_idle(offset) || (offset == R_CTRL && data[0] && !enabled())) begin
      sure = busy_must;
      perhaps = busy_may;
    end
  endfunction

  protected function void change_enable(bit value);
    if (value == enabled()) return;
    if (value) begin
      next_tick = cycle + 1 + int'(stored[R_REFRESH][12:0]);
      debt.clear(); refresh_time.clear();
      open_banks = '0;
    end else begin
      disabled_at = cycle;
      draining = 1'b1; drain_from = cycle + 1; unsure_ticks = 0;
    end
  endfunction

  // Commands of one kind in a cycle that the ring still has, or has already
  protected function int counted_in(int at, int n);
    static ddr_pkg::command_e kinds[4] = '{ddr_pkg::READ, ddr_pkg::WRITE, ddr_pkg::ACTIVATE, ddr_pkg::REFRESH};
    counted_in = 0;
    if (at < 0 || ports_in(at).rst_n !== 1'b1 || ports_in(at).phy_cs_n === 4'hf) return 0;
    for (int phase = 0; phase < 4; phase++) if (command_in(ports_in(at), phase).kind == kinds[n]) counted_in++;
  endfunction

  protected function void check_read(bit [11:0] offset, logic [31:0] value);
    bit [31:0] want = stored[offset];
    case (offset)
      R_STATUS: begin
        if (value[0] === 1'b0 ? busy_must : !busy_may)
          problem("SCB_REGISTER", $sformatf("STATUS.BUSY is %b, with %0d reads and %0d writes outstanding, %0d requests without a command, and CTRL.ENABLE %b",
            value[0], reads.size(), writes.size(), unserved, enabled()));
        else if (value[0] === 1'b0) not_busy_now();
        if (!debt.seen(value[7:4])) problem("SCB_REGISTER", $sformatf("STATUS.REF_DEBT is %0d. It can have the values of the bits %b", value[7:4], debt.values()));
        want = {24'h0, value[7:4], 3'b000, value[0]};
      end
      R_INT_STATUS: begin
        for (int b = 0; b < 3; b++)
          if (!interrupts.seen(b, value[b], cycle)) problem("SCB_REGISTER", $sformatf("INT_STATUS is %b, and its bit %0d must be %b", value[2:0], b, !value[b]));
        want = {29'h0, value[2:0]};
      end
      R_ERR_INFO: want = error_log.info();
      R_ERR_ADDR: want = error_log.addr;
      R_STAT_RD, R_STAT_WR, R_STAT_ACT, R_STAT_REF: begin
        int n = int'(offset - R_STAT_RD) / 4;
        if (!counters[n].seen(value, counted_least(cycle, n), counted_most(cycle, n)))
          problem("SCB_REGISTER", $sformatf("the counter at %h is %0d, and %0d to %0d commands count since the clear and the last read, which gave %0d", offset, value, counters[n].low,
            counters[n].high, counters[n].last));
        return;
      end
      R_STAT_CYCLES: begin
        if (!busy_cycles.seen(value))
          problem("SCB_REGISTER", $sformatf("STAT_CYCLES is %0d, and with the last read STATUS.BUSY was 1 in %0d to %0d cycles", value, busy_cycles.least, busy_cycles.most));
        return;
      end
      default: ;
    endcase
    if (value !== want) problem("SCB_REGISTER", $sformatf("the register at %h is %h and not %h", offset, value, want));
  endfunction

  // For tests ----------------------------------------------------------------------------------------------------------------------

  // The bench has set all five counters (t_count_wrap). The block has been idle for more than AHEAD cycles
  function void counters_set(bit [31:0] value);
    foreach (counters[n]) counters[n].set(value, total[n]);
    busy_cycles.set(value);
  endfunction

  // No burst is outstanding, and each request has had its command
  function bit all_served();
    return reads.size() == 0 && writes.size() == 0 && unserved == 0;
  endfunction

  // The refresh debt that is certain, AHEAD cycles ago
  function int owed();
    return debt.least();
  endfunction

  function void outstanding(output int open_reads, output int open_writes);
    open_reads = reads.size(); open_writes = writes.size();
  endfunction

  // Writes whose address the block has taken, but not yet all of their data
  function int missing_data();
    return need_data.size();
  endfunction

  function bit [31:0] register_value(bit [11:0] offset);
    return stored[offset];
  endfunction

  virtual function void check_phase(uvm_phase phase);
    judge_end();
  endfunction

  function void judge_end();
    if (reads.size() + writes.size() > 0) problem("SCB_MISSING", $sformatf("the test ends with %0d reads and %0d writes outstanding", reads.size(), writes.size()));
    if (unserved > 0) problem("SCB_MISSING", $sformatf("the test ends, and %0d requests had no READ or WRITE", unserved));
    if (write_slots.size() > 0) problem("SCB_MISSING", "the test ends before the data of a WRITE");
    missing += reads.size() + writes.size() + unserved;
  endfunction

  virtual function void report_phase(uvm_phase phase);
    string kinds, passes;
    foreach (commands[kind]) kinds = {kinds, $sformatf(" %0s %0d", kind.name(), commands[kind])};
    foreach (passes_seen[n]) passes = {passes, $sformatf(" %0d:%0d", n, passes_seen[n])};
    `uvm_info("SCB_SEEN", $sformatf("refused bursts %0d, dropped by a reset %0d, outstanding up to %0d reads and %0d writes, commands%0s, requests by passes%0s",
      refused_bursts, dropped, most_reads, most_writes, kinds, passes), UVM_LOW)
    `uvm_info("SCB_REFRESH_SEEN", $sformatf("REFRESH while urgent %0d, at most %0d of 160 slots after the time began. While idle %0d, at most %0d", refresh_time.urgent_times,
      refresh_time.longest_urgent, refresh_time.idle_times, refresh_time.longest_idle), UVM_LOW)
    `uvm_info("SCOREBOARD", $sformatf("SCOREBOARD: expected %0d completed %0d extra %0d missing %0d duplicate %0d", expected, completed, extra, missing,
      duplicate), UVM_NONE)
  endfunction
endclass
