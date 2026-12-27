# kirimasim-uvm-ddr

[日本語](README.ja.md) · This English text is the main version; where the two differ, this text holds.

`ddr_mc` is a small memory controller for one DDR4 SDRAM, with an AXI4 port. This repository verifies it with open-source tools: [kirimasim](https://github.com/kurochan001/kirimasim), UVM and formal checkers. The bench is to reach from the AXI4 port to the pins of the DRAM, with a slot for a foreign model of the DRAM and one C driver for the block and for the chip top. The repository was made from [kirimasim-uvm-template](https://github.com/kurochan001/kirimasim-uvm-template).

The RTL is written and waits for a review. There is no UVM bench around it yet. The maintainer has approved the specification, the item table and the plan workbook, except for later changes that still wait for approval. [HANDOFF.md](HANDOFF.md) says where the work stands.

## Start here

| Question | Document |
| --- | --- |
| What is planned, in which steps, and what the tools lack | [Project plan](docs/ddr/PLAN.md) |
| What the controller does | [Specification](docs/dut/ddr_mc_spec.docx) in Word, its [text](vplan/spec.txt), and its [registers](docs/dut/registers.md) |
| What has to be verified, and how | [Item table](vplan/ddr_mc_items.xlsx) in Excel, and its [copy in text](vplan/ddr_mc_items.sheets.toml) |
| Which method for which block, when it is complete, the risks and the schedule | [Plan workbook](vplan/ddr_mc_plan.xlsx) in Excel, and its [copy in text](vplan/ddr_mc_plan.toml) |
| What was tried before the design | [Trials of step D0](docs/notes/d0-trials.md) |
| How the RTL is built, and what has been shown about it | [Record of step D2](docs/notes/d2-rtl.md) |
| How the commands work | [Map of the documents](docs/README.md). Most of them came with the template |

## Run the checks

Set up the tools as the [user manual](docs/manual/USER_MANUAL.md#set-up) describes. Then:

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
| `rtl/common/`, `tb/agents/` | A FIFO, and the agents for APB, the AXI4 memory and an interrupt, from the template |
| `tests/` | The tests of the scripts, and small simulations of the parts |
| `scripts/dv.py` | The entry point of the commands |
| `docs/PLAN.md`, most of `docs/notes/` | The plan and the records of the template. They explain the scripts and are not the plan of this project |

## What this project does not show

The PHY and the DRAM are models without delays, training or termination. The specification rests on two public documents of a DRAM manufacturer. Nothing here claims to conform to a standard of JEDEC or to DFI.

## Licence

Apache License 2.0 with LLVM Exceptions ([LICENSE](LICENSE)). The files that came from the template start with `Copyright (c) 2026 The kirimasim-uvm-template Authors`, and those of this project with `Copyright (c) 2026 The kirimasim-uvm-ddr Authors`.
