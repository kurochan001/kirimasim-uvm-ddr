// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The tests of ddr_mc, written from the specification and the item table
package ddr_mc_test_pkg;
  import uvm_pkg::*;
  import apb_agent_pkg::*;
  import axi4_pkg::*;
  import axi4_mem_agent_pkg::*;
  import axi4_mgr_agent_pkg::*;
  import irq_agent_pkg::*;
  import ddr_mc_reg_pkg::*;
  import ddr_pkg::limits_t;
  import ddr_rules_pkg::*;
  import ddr_mc_ports_pkg::*;
  import ddr_mc_sw_pkg::*;
  import ddr_mc_env_pkg::*;
  import tb_util_pkg::*;
  `include "uvm_macros.svh"
  `include "ddr_mc_base_test.svh"
  `include "ddr_mc_mode_sw.svh"
  `include "ddr_mc_seqs.svh"
  `include "ddr_mc_start_tests.svh"
  `include "ddr_mc_register_tests.svh"
  `include "ddr_mc_traffic_tests.svh"
  `include "ddr_mc_refused_tests.svh"
  `include "ddr_mc_limit_tests.svh"
  `include "ddr_mc_axi_tests.svh"
  `include "ddr_mc_refresh_tests.svh"
  `include "ddr_mc_rule_tests.svh"
  `include "ddr_mc_goal_tests.svh"
  `include "ddr_mc_perf_tests.svh"
  `include "ddr_mc_d6_register_tests.svh"
  `include "ddr_mc_d6_enable_tests.svh"
  `include "ddr_mc_d6_start_tests.svh"
  `include "ddr_mc_d6_coverage_tests.svh"
  `include "ddr_mc_d6_traffic_tests.svh"
  `include "ddr_mc_d6_perf_tests.svh"
  `include "ddr_mc_d6_order_tests.svh"
  `include "ddr_mc_d6_phy_tests.svh"
  `include "ddr_mc_d6_limit_tests.svh"
  `include "ddr_mc_d6_refresh_tests.svh"
  `include "ddr_mc_d6_random_tests.svh"
endpackage
