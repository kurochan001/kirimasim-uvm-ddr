// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Measures what chapter 7 of the specification limits, from the ports alone, and watches the conditions of section 7.1.
// It knows no limit: a test hands a value over with measure(), and the item table has the limit.
//
// A number of cycles is counted as section 7.2 says: the rising edges after the first event, up to and including that of
// the second. So it is the difference of the numbers of the two cycles.
class ddr_mc_perf_monitor extends uvm_component;
  uvm_analysis_imp #(ddr_mc_ports_t, ddr_mc_perf_monitor) analysis_export;

  // The measurement that runs, or the last one. Bursts count from start() on
  int          first_cycle, last_cycle;                // the first address handshake, the last handshake of a read beat or response
  longint      bytes;
  int          latencies[$], latency_max;              // of each read: from its address to its first beat
  int          columns, activates, turns, turn_clocks, refreshes, refresh_clocks;

  protected bit    running, any_refresh;
  protected int    want_reads, want_writes;            // bursts that the manager has still to offer
  protected int    cycle, beats_owed, offered[2];
  protected int    read_since[16][$];
  protected bit    read_begun[16];
  protected int    last_column = -1, refresh_since = -1;
  protected bit    last_was_write;
  protected int    line_due[$];                        // the cycles in which the PHY has to return a line
  protected int    broken;
  protected string broken_what;
  protected string names[$], units[$], numbers[$];

  ddr_mc_scoreboard scoreboard;                        // for the values of the registers
  protected static bit [11:0] settings[10] = '{R_SCHED, R_MAP, R_REFRESH, R_TIM0, R_TIM1, R_TIM2, R_TIM3, R_LAT, R_INT_ENABLE, R_INT_STATUS};

  `uvm_component_utils(ddr_mc_perf_monitor)

  function new(string name, uvm_component parent);
    super.new(name, parent);
    analysis_export = new("analysis_export", this);
  endfunction

  // For tests -------------------------------------------------------------------------------------------------------------

  // Call it before the first burst, while the block has nothing to do. `reads` and `writes` are the bursts of the measurement.
  // An interval of the refresh may end during it only with `with_refresh`.
  function void start(int reads, int writes, bit with_refresh = 1'b0);
    running = 1'b1; any_refresh = with_refresh;
    want_reads = reads; want_writes = writes;
    first_cycle = -1; last_cycle = -1; bytes = 0; latencies.delete(); latency_max = 0;
    columns = 0; activates = 0; turns = 0; turn_clocks = 0; refreshes = 0; refresh_clocks = 0;
    beats_owed = 0; offered[0] = 0; offered[1] = 0; last_column = -1; refresh_since = -1; line_due.delete();
    broken = 0; broken_what = "";
  endfunction

  function int cycles();
    return last_cycle - first_cycle;
  endfunction

  // Ends the measurement. A broken condition is an error, because the value would say nothing about the limit. `changed` has the
  // registers that the measure of section 7.2 names.
  function void stop(bit [11:0] changed[$] = '{});
    running = 1'b0;
    foreach (settings[n]) begin
      bit [11:0] offset = settings[n];
      if (offset inside {changed}) continue;
      if (scoreboard.register_value(offset) != reset_value(offset)) condition($sformatf("the register at %h has not its reset value", offset));
    end
    if (want_reads > 0 || want_writes > 0) condition($sformatf("%0d reads and %0d writes did not come", want_reads, want_writes));
    if (!any_refresh && refreshes > 0) condition("a REFRESH came");
    if (broken > 0) `uvm_error("PERF_CONDITIONS", $sformatf("%0d times a condition of section 7.1 was broken, first: %s", broken, broken_what))
  endfunction

  function void measure(string name, string number, string unit);
    names.push_back(name); numbers.push_back(number); units.push_back(unit);
    `uvm_info("PERF", $sformatf("%s %s %s", name, number, unit), UVM_LOW)
  endfunction

  // The values of the measurement beside the one that has a limit
  function void measure_all();
    real sum = 0;
    foreach (latencies[n]) sum += latencies[n];
    measure("cycles", $sformatf("%0d", cycles()), "cycles");
    measure("bytes", $sformatf("%0d", bytes), "bytes");
    if (cycles() > 0) measure("throughput", $sformatf("%0.2f", real'(bytes) / cycles()), "bytes per cycle");
    if (latencies.size() > 0) begin
      measure("latency_mean", $sformatf("%0.1f", sum / latencies.size()), "cycles");
      measure("latency_max", $sformatf("%0d", latency_max), "cycles");
    end
    if (columns > 0) measure("open_row", $sformatf("%0.1f", 100.0 * (columns > activates ? columns - activates : 0) / columns), "percent");
    measure("turns", $sformatf("%0d", turns), "changes of direction");
    measure("turn_clocks", $sformatf("%0d", turn_clocks), "clocks of the DRAM");
    measure("refreshes", $sformatf("%0d", refreshes), "commands");
    measure("refresh_clocks", $sformatf("%0d", refresh_clocks), "clocks of the DRAM");
  endfunction

  // The cycles --------------------------------------------------------------------------------------------------------------

  protected function void condition(string what);
    if (broken++ == 0) broken_what = $sformatf("%s (cycle %0d)", what, cycle);
  endfunction

  virtual function void write(ddr_mc_ports_t t);
    cycle++;
    if (!running) return;
    if (t.rst_n !== 1'b1) begin condition("a reset came"); return; end
    conditions(t);
    if (t.arvalid === 1'b1 && t.arready === 1'b1) begin
      if (first_cycle < 0) first_cycle = cycle;
      read_since[t.arid].push_back(cycle);
      want_reads--; offered[0]++;
    end
    if (t.awvalid === 1'b1 && t.awready === 1'b1) begin
      if (first_cycle < 0) first_cycle = cycle;
      beats_owed += int'(t.awlen) + 1;
      want_writes--; offered[1]++;
    end
    if (t.wvalid === 1'b1 && t.wready === 1'b1) beats_owed--;
    if (t.rvalid === 1'b1 && t.rready === 1'b1 && read_since[t.rid].size() > 0) begin
      last_cycle = cycle; bytes += 8;
      if (!read_begun[t.rid]) begin
        int latency = cycle - read_since[t.rid][0];
        latencies.push_back(latency);
        if (latency > latency_max) latency_max = latency;
      end
      read_begun[t.rid] = !t.rlast;
      if (t.rlast) void'(read_since[t.rid].pop_front());
    end
    if (t.wvalid === 1'b1 && t.wready === 1'b1) bytes += $countones(t.wstrb);
    if (t.bvalid === 1'b1 && t.bready === 1'b1) last_cycle = cycle;
    if (t.phy_cs_n !== 4'hf) for (int phase = 0; phase < 4; phase++) command(command_in(t, phase).kind, 4 * cycle + phase);
  endfunction

  protected function void command(ddr_pkg::command_e kind, int slot);
    case (kind)
      ddr_pkg::ACTIVATE: activates++;
      ddr_pkg::REFRESH: begin
        refreshes++;
        if (refresh_since < 0) refresh_since = last_column;
      end
      ddr_pkg::READ, ddr_pkg::WRITE: begin
        bit write = kind == ddr_pkg::WRITE;
        columns++;
        if (refresh_since >= 0) refresh_clocks += slot - refresh_since - 4;
        else if (last_column >= 0 && write != last_was_write) begin turns++; turn_clocks += slot - last_column - 4; end
        refresh_since = -1; last_column = slot; last_was_write = write;
        // The PHY returns the line in the second cycle after the one with the last slot of its data
        if (!write) line_due.push_back((slot + int'(scoreboard.register_value(R_LAT) & 32'h1f) + 3) / 4 + 2);
      end
      default: ;
    endcase
  endfunction

  // Section 7.1
  protected function void conditions(ddr_mc_ports_t t);
    bit due = line_due.size() > 0 && line_due[0] == cycle;
    if (t.rready !== 1'b1 || t.bready !== 1'b1) condition("RREADY or BREADY is 0");
    if (want_reads > 0 && offered[0] > 0 && t.arvalid !== 1'b1) condition("the manager does not offer the next read");
    if (want_writes > 0 && offered[1] > 0 && t.awvalid !== 1'b1) condition("the manager does not offer the next write");
    if (beats_owed > 0 && t.wvalid !== 1'b1) condition("the manager does not offer the next beat of data");
    if (t.phy_rddata_valid !== due) condition(due ? "the PHY returns a line too late" : "the PHY returns a line too early");
    if (due) void'(line_due.pop_front());
    if (t.arvalid === 1'b1 && (t.arid !== 4'(offered[0] % 8) || refused(t.araddr, t.arsize, t.arburst))) condition("a read has another ID than its turn, or it is refused");
    if (t.awvalid === 1'b1 && (t.awid !== 4'(offered[1] % 8) || refused(t.awaddr, t.awsize, t.awburst))) condition("a write has another ID than its turn, or it is refused");
  endfunction

  protected function bit refused(bit [31:0] addr, bit [2:0] size, bit [1:0] burst);
    return size != 3 || burst != INCR || !inside_memory(scoreboard.register_value(R_MAP) >> 4, addr);
  endfunction

  // perf.json, which docs/manual/REFERENCE.md describes --------------------------------------------------------------------

  virtual function void report_phase(uvm_phase phase);
    string path;
    int    file;
    if (names.size() == 0 || !$value$plusargs("PERF_FILE=%s", path)) return;
    file = $fopen(path, "w");
    if (file == 0) begin `uvm_error("PERF_FILE", {"cannot write ", path}) return; end
    $fdisplay(file, "{\n \"schema\": \"kirimasim-uvm-template.perf/1\",\n \"values\": [");
    foreach (names[n])
      $fdisplay(file, "  {\"name\": \"%s\", \"unit\": \"%s\", \"value\": \"%s\"}%s", names[n], units[n], numbers[n], n == names.size() - 1 ? "" : ",");
    $fdisplay(file, " ]\n}");
    $fclose(file);
  endfunction
endclass
