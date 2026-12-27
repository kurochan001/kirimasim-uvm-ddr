// Copyright (c) 2026 The kirimasim-uvm-ddr Authors
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// The AXI4 manager agent: it plays the masters in front of a design with an AXI4 port. The rules of the bus are the
// assertions of axi4_if, and the monitor is that of the memory agent, which follows the signals alone.
package axi4_mgr_agent_pkg;
  import uvm_pkg::*;
  import axi4_pkg::*;
  import axi4_mem_agent_pkg::*;
  `include "uvm_macros.svh"
  `include "axi4_mgr_item.svh"
  `include "axi4_mgr_cfg.svh"
  `include "axi4_mgr_sequencer.svh"
  `include "axi4_mgr_driver.svh"
  `include "axi4_mgr_coverage.svh"
  `include "axi4_mgr_agent.svh"
  `include "axi4_mgr_seqs.svh"
endpackage
