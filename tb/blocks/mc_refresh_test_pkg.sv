// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The items REF-03 and REF-05 with mc_refresh alone. At the ports of the whole block nobody can choose the cycle in which a refresh is
// retired. Here the test plays the scheduler, so it can: one cycle before the end of an interval, on it and after it, at each debt.
//
// The account follows section 5.8 and knows nothing of the block but its ports. In each cycle the refreshes that became due are those that
// were retired, those that were lost at a debt of 9, and those that STATUS.REF_DEBT still has.
package mc_refresh_test_pkg;
  import uvm_pkg::*;
  import tb_util_pkg::*;
  `include "uvm_macros.svh"

  class refresh_account;
    int unsigned due, retired, lost, age;              // since the enable. age: the cycles of the interval so far
    bit          working;                              // CTRL.ENABLE was 1, and the work has not ended since

    function void clear();
      due = 0; retired = 0; lost = 0; age = 0; working = 1'b0;
    endfunction

    function int debt();
      return int'(due) - int'(retired) - int'(lost);
    endfunction

    // The interval ends at the edge that ends this cycle. After the last request of a disabled block none ends any more (section 5.1)
    function bit tick(bit enable, bit work, int unsigned trefi);
      return (enable || working && work) && age == trefi - 1;
    endfunction

    function void step(bit enable, bit work, bit rested, bit refresh, int unsigned trefi);
      bit now = tick(enable, work, trefi), at_most = debt() == 9;
      bit ended = !enable && !work && rested && debt() == 0;
      if (!enable && !working) begin clear(); return; end
      if (now) due++;
      if (refresh) retired++;
      if (now && !refresh && at_most) lost++;
      if (now) age = 0; else if (enable || work) age++;
      working = !ended;
      if (ended) clear();
    endfunction
  endclass

  class t_refresh_alone extends uvm_test;
    virtual mc_refresh_if   vif;
    virtual clk_rst_if      clk_rst;
    tb_goals                goals;
    refresh_account         account;
    protected int           cycles, ends_at_nine[2];   // ends of an interval at a debt of 9: without a retirement, and with one

    `uvm_component_utils(t_refresh_alone)

    function new(string name, uvm_component parent);
      super.new(name, parent);
      account = new;
    endfunction

    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      goals = tb_goals::type_id::create("goals");
      if (!uvm_config_db#(virtual mc_refresh_if)::get(this, "", "vif", vif) || !uvm_config_db#(virtual clk_rst_if)::get(this, "", "clk_rst", clk_rst))
        `uvm_fatal("CFG", "the top module did not give both interfaces")
    endfunction

    // The judge. It looks at each cycle at the edge that ends it
    protected task judge();
      forever begin
        @(vif.cb);
        if (vif.cb.rst_n !== 1'b1) begin account.clear(); continue; end
        cycles++;
        compare();
        if (vif.cb.enable || account.working) begin
          bit tick = account.tick(vif.cb.enable, vif.cb.work, vif.cb.trefi);
          if (tick && account.debt() == 9) ends_at_nine[vif.cb.refresh]++;
        end
        account.step(vif.cb.enable, vif.cb.work, vif.cb.rested, vif.cb.refresh, vif.cb.trefi);
      end
    endtask

    protected function void compare();
      int debt = account.debt();
      bit busy = vif.cb.enable || account.working, tick = account.tick(vif.cb.enable, vif.cb.work, vif.cb.trefi);
      bit urgent = busy && debt > int'(vif.cb.postpone);
      if (int'(vif.cb.debt) !== debt)
        `uvm_error("REFRESH_ACCOUNT", $sformatf("cycle %0d: %0d refreshes became due, %0d were retired and %0d lost, and the debt is %0d", cycles, account.due, account.retired, account.lost, vif.cb.debt))
      if (vif.cb.urgent !== urgent)
        `uvm_error("REFRESH_URGENT", $sformatf("cycle %0d: urgent is %b with the debt %0d and POSTPONE %0d", cycles, vif.cb.urgent, debt, vif.cb.postpone))
      if (vif.cb.late !== (tick && !vif.cb.refresh && debt == 8))
        `uvm_error("REFRESH_LATE", $sformatf("cycle %0d: late is %b with the debt %0d, %0s an interval that ends here, and %0s a retirement", cycles, vif.cb.late, debt, tick ? "with" : "without", vif.cb.refresh ? "with" : "without"))
      // Between these two a refresh may wait or come early (section 5.8)
      if (busy && debt == 0 && vif.cb.want !== 1'b0) `uvm_error("REFRESH_WANTED", $sformatf("cycle %0d: a REFRESH is wanted, and none is due", cycles))
      if (busy && debt > 0 && (urgent || !vif.cb.waiting) && vif.cb.want !== 1'b1)
        `uvm_error("REFRESH_WANTED", $sformatf("cycle %0d: no REFRESH is wanted with the debt %0d, POSTPONE %0d, and %0s request", cycles, debt, vif.cb.postpone, vif.cb.waiting ? "a" : "no"))
    endfunction

    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      name_goals();
      vif.idle();
      clk_rst.reset(3);
      fork judge(); join_none
      for (int postpone = 0; postpone < 8; postpone++) hold_until_urgent(postpone);
      for (int debt = 1; debt <= 9; debt++) for (int place = 0; place < 3; place++) retire_beside_tick(debt, place - 1);
      repeat (12) random_time();
      goals.hit("an interval ended at a debt of 9 without a retirement, and the refresh was lost", ends_at_nine[0] > 0);
      goals.hit("an interval ended at a debt of 9 with a retirement on the same edge", ends_at_nine[1] > 0);
      `uvm_info("ACCOUNT", $sformatf("%0d cycles, %0d refreshes lost at the debt 9, and %0d ends of an interval at 9 with a retirement", cycles, ends_at_nine[0], ends_at_nine[1]), UVM_LOW)
      phase.drop_objection(this);
    endtask

    virtual function void report_phase(uvm_phase phase);
      goals.report();
    endfunction

    protected function string place_name(int offset);
      return offset < 0 ? "one cycle before" : offset == 0 ? "on" : "one cycle after";
    endfunction

    protected function void name_goals();
      for (int p = 0; p < 8; p++) begin
        goals.need($sformatf("with POSTPONE %0d the debt %0d was not urgent while a request waited", p, p));
        goals.need($sformatf("with POSTPONE %0d the debt %0d was urgent", p, p + 1));
      end
      for (int n = -1; n < 2; n++) begin
        goals.need({"a refresh was retired ", place_name(n), " the end of an interval, at a debt below 9"});
        goals.need({"a refresh was retired ", place_name(n), " the end of an interval, at the debt 9"});
      end
      goals.need("an interval ended at a debt of 9 without a retirement, and the refresh was lost");
      goals.need("an interval ended at a debt of 9 with a retirement on the same edge");
      goals.need("the work ended after a disable");
    endfunction

    // The settings change while the block is off
    protected task begin_work(int postpone, int trefi);
      vif.trefi <= 13'(trefi); vif.postpone <= 3'(postpone);
      vif.waiting <= 1'b1; vif.work <= 1'b1; vif.rested <= 1'b0; vif.refresh <= 1'b0;
      vif.enable <= 1'b1;
      @(vif.cb);
    endtask

    // All that is due is retired, and then the work ends
    protected task end_work();
      vif.enable <= 1'b0; vif.waiting <= 1'b0; vif.work <= 1'b0; vif.rested <= 1'b1;
      while (account.working || vif.cb.run !== 1'b0) begin
        @(vif.cb);
        #1ps;
        vif.refresh <= account.debt() > 0;
      end
      vif.refresh <= 1'b0;
      goals.hit("the work ended after a disable");
      repeat (3) @(vif.cb);
    endtask

    // The debt grows until the block says that it is urgent. A request waits all the time
    protected task hold_until_urgent(int postpone);
      begin_work(postpone, $urandom_range(80, 64));
      repeat (12 * 80) begin
        @(vif.cb);
        #1ps;
        if (int'(vif.debt) == postpone && !vif.urgent) goals.hit($sformatf("with POSTPONE %0d the debt %0d was not urgent while a request waited", postpone, postpone));
        if (vif.urgent) break;
      end
      goals.hit($sformatf("with POSTPONE %0d the debt %0d was urgent", postpone, postpone + 1), vif.urgent && int'(vif.debt) == postpone + 1);
      end_work();
    endtask

    // One retirement at the chosen place, when the debt is `debt`, and then two more intervals
    protected task retire_beside_tick(int debt, int offset);
      int trefi = $urandom_range(80, 64), at = offset < 0 ? trefi - 2 : offset == 0 ? trefi - 1 : 0;
      bit done = 1'b0;
      begin_work($urandom_range(7), trefi);
      repeat (15 * 80) begin
        @(vif.cb);
        #1ps;                                          // the account is that of the cycle that begins now
        vif.refresh <= 1'b0;
        if (!done && account.debt() == debt && int'(account.age) == at) begin
          vif.refresh <= 1'b1;
          done = 1'b1;
          goals.hit({"a refresh was retired ", place_name(offset), " the end of an interval, ", debt < 9 ? "at a debt below 9" : "at the debt 9"});
        end
        if (done && int'(account.due) > debt + 3) break;
      end
      vif.refresh <= 1'b0;
      end_work();
    endtask

    // Requests, retirements and a disable at random
    protected task random_time();
      int often = $urandom_range(120, 20);
      begin_work($urandom_range(7), $urandom_range(3) == 0 ? $urandom_range(400, 64) : $urandom_range(90, 64));
      repeat (3000) begin
        @(vif.cb);
        #1ps;
        vif.refresh <= account.debt() > 0 && $urandom_range(often) == 0;
        if ($urandom_range(30) == 0) begin
          bit waits = 1'($urandom_range(1));
          vif.waiting <= waits; vif.work <= waits || $urandom_range(1);
        end
      end
      vif.refresh <= 1'b0;
      vif.work <= 1'b1; vif.waiting <= 1'b1; vif.enable <= 1'b0;             // the last requests, during which the intervals go on
      repeat ($urandom_range(200)) @(vif.cb);
      end_work();
    endtask
  endclass
endpackage
