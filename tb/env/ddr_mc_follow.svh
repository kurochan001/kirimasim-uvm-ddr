// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// What the ports show of bursts, requests, rows and refreshes, for the goals of tests and for checks that do not rest on the
// scoreboard. It judges nothing. A test calls step() once in each cycle, and then the variables tell the state of this cycle: with the
// handshakes of all cycles before it, and with the commands of this one.
class ddr_mc_follow;
  typedef struct packed {
    place_t place;
    int     number;                // in its direction, from 0
    bit     waits;                 // section 1.4: a read from its address on, a write from the last beat of its line on
    int     since;                 // the first cycle in which it waits
  } request_t;
  typedef struct packed {
    bit       write;
    request_t request;
    int       older;               // requests of its direction before it that have no command yet
    int       slot;
  } served_t;
  typedef struct packed {
    int first, half, beats;        // the first request, or -1 for a refused burst, the half line of the next beat, and the beats to come
  } data_t;

  int       cycle;
  request_t queue[2][$];           // by direction: the requests without a command, in their order
  int       outstanding[2];        // bursts, as section 2.3 counts them
  int       ids[2][16];            // and those with each ID
  bit [7:0] open;                  // the banks
  bit [15:0] row[8];
  served_t  served[$];             // the READs and WRITEs of this cycle
  command_t commands[$];           // and all commands of this cycle
  int       phases[$];

  // The refresh of the enabled block (section 5.8). The first interval begins in the cycle `first`
  bit       enabled;
  int       first, trefi = 1560, postpone = 7, sent, refreshes;

  protected ddr_mc_ports_t last;
  protected bit [1:0]      map_mode = 2'd1, map_rows = 2'd2;
  protected int            numbers[2];
  protected data_t         data[$];

  function void clear();
    foreach (queue[d]) begin queue[d].delete(); outstanding[d] = 0; numbers[d] = 0; foreach (ids[d][n]) ids[d][n] = 0; end
    data.delete(); served.delete(); commands.delete(); phases.delete();
    open = '0; enabled = 1'b0; sent = 0;
    trefi = int'(reset_value(R_REFRESH) & 32'h1fff); postpone = 7; map_mode = 2'd1; map_rows = 2'd2;
    last = '0;
  endfunction

  // Refreshes that are due and have no REFRESH yet. The block may have retired one of them up to 3 cycles before its REFRESH.
  function int owed();
    return enabled ? (cycle - first) / trefi - sent : 0;
  endfunction

  // Cycles until the edge that ends the interval
  function int to_tick();
    return trefi - (cycle - first) % trefi;
  endfunction

  // The oldest request of a direction to this line, or -1. With `waiting` only one that waits counts
  function int find(bit write, place_t place, bit waiting = 1'b0);
    foreach (queue[write][n]) if (queue[write][n].place == place && (!waiting || queue[write][n].waits)) return n;
    return -1;
  endfunction

  function bit is_open(place_t place);
    return open[{place.group, place.bank}] && row[{place.group, place.bank}] == place.row;
  endfunction

  // The lines of a burst, or none when the block refuses it
  function void lines_of(bit [31:0] addr, bit [7:0] len, bit [2:0] size, bit [1:0] burst, ref place_t places[$]);
    bit [27:0] to = 28'((addr[31:3] + 29'(len)) >> 1);
    places.delete();
    if (size != 3 || burst != INCR || !inside_memory(map_rows, addr)) return;
    for (bit [27:0] line = addr[31:4]; line <= to; line++) places.push_back(place_of(map_mode, {line, 4'h0}));
  endfunction

  function void step(ddr_mc_ports_t p);
    cycle++;
    served.delete(); commands.delete(); phases.delete();
    if (p.rst_n !== 1'b1) begin clear(); return; end
    handshakes();
    last = p;
    if (p.phy_cs_n !== 4'hf) for (int phase = 0; phase < 4; phase++) command(command_in(p, phase), phase);
  endfunction

  // Those of the cycle before this one
  protected function void handshakes();
    if (last.psel && last.penable && last.pready && !last.pslverr && last.pwrite)
      case (last.paddr)
        R_CTRL: begin
          if (last.pwdata[0] && !enabled) begin first = cycle; sent = 0; end
          enabled = last.pwdata[0];
        end
        R_MAP:     begin map_mode = last.pwdata[1:0]; map_rows = last.pwdata[5:4]; end
        R_REFRESH: begin trefi = int'(last.pwdata[12:0]); postpone = int'(last.pwdata[18:16]); end
        default: ;
      endcase
    if (last.wvalid && last.wready) beat();
    if (last.arvalid && last.arready) address(1'b0, last.arid, last.araddr, last.arlen, last.arsize, last.arburst);
    if (last.awvalid && last.awready) address(1'b1, last.awid, last.awaddr, last.awlen, last.awsize, last.awburst);
    if (last.rvalid && last.rready && last.rlast) begin outstanding[0]--; ids[0][last.rid]--; end
    if (last.bvalid && last.bready) begin outstanding[1]--; ids[1][last.bid]--; end
  endfunction

  protected function void address(bit write, bit [3:0] id, bit [31:0] addr, bit [7:0] len, bit [2:0] size, bit [1:0] burst);
    place_t   places[$];
    request_t r;
    data_t    d;
    outstanding[write]++; ids[write][id]++;
    lines_of(addr, len, size, burst, places);
    d.first = places.size() == 0 ? -1 : numbers[write]; d.half = int'(addr[3]); d.beats = int'(len) + 1;
    if (write) data.push_back(d);
    foreach (places[n]) begin
      r.place = places[n]; r.number = numbers[write]++; r.waits = !write; r.since = cycle;
      queue[write].push_back(r);
    end
  endfunction

  protected function void beat();
    if (data.size() == 0) return;
    data[0].beats--;
    if (data[0].first >= 0 && (data[0].half % 2 == 1 || data[0].beats == 0))
      foreach (queue[1][n]) if (queue[1][n].number == data[0].first + data[0].half / 2) begin queue[1][n].waits = 1'b1; queue[1][n].since = cycle; end
    data[0].half++;
    if (data[0].beats == 0) void'(data.pop_front());
  endfunction

  protected function void command(command_t c, int phase);
    bit [2:0] bank = {c.group, c.bank};
    if (c.kind == ddr_pkg::DES) return;
    commands.push_back(c); phases.push_back(phase);
    case (c.kind)
      ddr_pkg::ACTIVATE:      begin open[bank] = 1'b1; row[bank] = c.a[15:0]; end
      ddr_pkg::PRECHARGE:     open[bank] = 1'b0;
      ddr_pkg::PRECHARGE_ALL: open = '0;
      ddr_pkg::REFRESH:       begin refreshes++; if (enabled) sent++; end
      ddr_pkg::READ, ddr_pkg::WRITE: begin
        served_t s;
        int      n;
        s.write = c.kind == ddr_pkg::WRITE; s.slot = 4 * cycle + phase;
        n = find(s.write, '{row[bank], c.group, c.bank, c.a[9:3]}, 1'b1);
        if (n < 0) return;                             // the scoreboard reports it
        s.request = queue[s.write][n]; s.older = n;
        queue[s.write].delete(n);
        served.push_back(s);
      end
      default: ;
    endcase
  endfunction
endclass
