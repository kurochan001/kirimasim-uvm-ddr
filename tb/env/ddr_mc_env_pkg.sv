// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The environment of ddr_mc: the agents, the register model, the C driver, the scoreboard, the performance monitor and the coverage
// The environment of ddr_mc: the agents, the register model, the C driver, the scoreboard, the performance monitor and the counter of waits
package ddr_mc_env_pkg;
  import uvm_pkg::*;
  import apb_agent_pkg::*;
  import axi4_pkg::*;
  import axi4_mem_agent_pkg::*;
  import axi4_mgr_agent_pkg::*;
  import irq_agent_pkg::*;
  import ddr_mc_reg_pkg::*;
  import ddr_mc_ports_pkg::*;
  import ddr_mc_sw_pkg::*;
  `include "uvm_macros.svh"
  `include "ddr_mc_spec.svh"
  `include "ddr_mc_order.svh"
  `include "ddr_mc_status.svh"
  `include "ddr_mc_refresh_time.svh"
  `include "ddr_mc_scoreboard.svh"
  `include "ddr_mc_perf_monitor.svh"
  `include "ddr_mc_distances.svh"
  `include "ddr_mc_coverage.svh"
  `include "ddr_mc_waits.svh"
  `include "ddr_mc_follow.svh"
  `include "ddr_mc_env.svh"
endpackage
