# kirimasim-uvm-ddr

We use AI to assist development. People decide specifications and acceptance. [AI policy](AI_POLICY.md)

[日本語](README.ja.md) · This English text is the main version; where the two differ, this text holds.

[Documentation guide](docs/README.md) · [User manual](docs/manual/USER_MANUAL.md) · [FAQ](docs/FAQ.md)

### Use of commercial simulators and other commercial EDA tools

Commercial software licenses may restrict reverse engineering, use of a product to develop competing products, and publication of comparisons and evaluation results.

To avoid license violations, keep development independent and make verification reproducible, this project prohibits the following activities regardless of the license terms of any individual product.

- Running commercial simulators or other commercial electronic design automation (EDA) tools for the purpose of development, investigation, comparison, or verification within this project
- Comparing behavior, performance or results with those of these products
- Reverse engineering these products or investigating how they work internally
- Asking a third party to perform any of the above activities
- Using or posting output or diagnostics from these products

This prohibition also covers third-party results, anonymized excerpts and summaries. Sharing this material through file attachments or external links is also prohibited.

Base implementation and verification on published standards and specifications, minimal examples you create to reproduce the behavior, analytical solutions, independent reference models and [open-source tools approved by the project](docs/OPEN_SOURCE_TOOLS.md).

## Project overview

`ddr_mc` is a small memory controller for one DDR4 SDRAM, with an AXI4 port. This repository verifies it with open-source tools: [kirimasim](https://github.com/kurochan001/kirimasim), UVM and formal checkers. The bench is to reach from the AXI4 port to the pins of the DRAM, with a slot for a foreign model of the DRAM and one C driver for the block and for the chip top. The repository was made from [kirimasim-uvm-template](https://github.com/kurochan001/kirimasim-uvm-template).

![The masters, ddr_mc, the PHY and the DRAM, and below them the way from the specification to the results](docs/diagrams/project_at_a_glance.svg)

The steps D0 to D5 of the plan are done: the specification, the RTL, the models of the DRAM and the PHY, and a UVM bench whose tests cover the items of priority 1. The coverage goals and the other items belong to the step D6, which is in work. The steps from D7 on have not begun. The maintainer has approved the specification, the item table and the plan workbook. [HANDOFF.md](HANDOFF.md) says where the work stands.

## Start here

| Question | Document |
| --- | --- |
| What is planned, in which steps, and what the tools lack | [Project plan](docs/ddr/PLAN.md) |
| What the controller does | [Specification](docs/dut/ddr_mc_spec.docx) in Word, its [text](vplan/spec.txt), and its [registers](docs/dut/registers.md) |
| What has to be verified, and how | [Item table](vplan/ddr_mc_items.xlsx) in Excel, and its [copy in text](vplan/ddr_mc_items.sheets.toml) |
| Which method for which block, when it is complete, the risks and the schedule | [Plan workbook](vplan/ddr_mc_plan.xlsx) in Excel, and its [copy in text](vplan/ddr_mc_plan.toml) |
| What was tried before the design | [Trials of step D0](docs/notes/d0-trials.md) |
| How the RTL is built, and what has been shown about it | [Record of step D2](docs/notes/d2-rtl.md) |
| How the bench is built, and what its regression has shown | [Record of step D5](docs/notes/d5-bench.md) |
| How the commands work | [Map of the documents](docs/README.md). Most of them came with the template |

## Run the checks

Install Python 3.12 or later and set up the tools as the [user manual](docs/manual/USER_MANUAL.md#set-up) describes. Then:

```sh
python3 tools/local_ci.py
```

`none` in its summary means that there is nothing of that kind to check yet, and `PART` that something was not run. Neither is a pass.

## What is here

| Place | Content |
| --- | --- |
| `docs/ddr/`, `docs/dut/`, `vplan/` | The project plan, the specification with the register table, the item table and the plan workbook |
| `rtl/`, `tb/formal/`, `mutants/` | The controller, a wrapper for the formal checkers, and the planted bugs |
| `rtl/regs/`, `tb/ral/` | The [register description](rtl/regs/ddr_mc_regs.toml) and what `scripts/gen_regs.py` makes from it |
| `rtl/common/`, `tb/agents/` | A FIFO, and the agents for APB, the AXI4 memory and an interrupt, from the template. `axi4_mgr`, which plays the masters on the AXI4 port, is of this project |
| `tb/ddr/` | The models of the DRAM and of the PHY, the monitors and the checker `ddr_rules` |
| `tb/env/`, `tb/sw/`, `tb/tests/`, `tb/top/` | The UVM bench, the C driver and the tests |
| `tests/` | The tests of the scripts, and small simulations of the parts |
| `scripts/dv.py` | The entry point of the commands |
| `docs/PLAN.md`, most of `docs/notes/` | The plan and the records of the template. They explain the scripts and are not the plan of this project |

## What this project does not show

The PHY and the DRAM are models without delays, training or termination. The specification rests on two public documents of a DRAM manufacturer. Nothing here claims to conform to a standard of JEDEC or to DFI.

## Licence

Apache License 2.0 with LLVM Exceptions ([LICENSE](LICENSE)). The files that came from the template start with `Copyright (c) 2026 The kirimasim-uvm-template Authors`, and those of this project with `Copyright (c) 2026 The kirimasim-uvm-ddr Authors`.
