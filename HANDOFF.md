# kirimasim-uvm-ddr handoff

[日本語](HANDOFF.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-28 · For Claude Code and Codex

What the next person or assistant has to know. Keep it short, and change it when the work moves on.

## Where the work stands

On 2026-12-27 the maintainer took the recommended answer to each of the eight [questions of the plan](docs/ddr/PLAN.md#questions-and-answers) and gave the go for the steps D0 and D1, and later that day for D2, D3 and D4. The steps D5 to D10 each need a go of their own.

D2 is written. Codex has [reviewed](docs/notes/review-d2.md) it, and its session has corrected what the review found: one fault of the design, which could keep read bursts waiting for ever, and 17 weak checks. Nobody has looked at the corrections yet. The [record](docs/notes/d2-rtl.md) has the blocks, the choices, the results, the corrections and what is not confirmed. In short:

- 12 files of RTL in [rtl/](rtl/), beside the registers;
- 11 formal targets, which pass;
- 24 planted bugs, which the simulations find. 14 of them also break a property;
- a simulation of each small block and of the whole design with random inputs, `mc_*` and `ddr_mc_*`. They are no UVM bench;
- the first measurement of section 7.2: every limit holds.

D0 is done:

- this repository, made with `dv.py create` from the template at `4f01bf7`, with every rule of [project.toml](project.toml) switched on;
- version 2 of the [plan](docs/ddr/PLAN.md), which moved here from the template;
- three [trials](docs/notes/d0-trials.md): the pins, the content of the DRAM in pages, and assertions with two clocks. The check `sims` runs short forms of them, `d0_pins`, `d0_pages`, `d0_two_clocks` and `d0_gaps`.

The checks passed in the first [run of CI](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52024700983) on ubuntu-24.04 and macos-26, with UVM 2020.3.2 and kirimasim 0.7.1. On 2026-12-27 the project moved to kirimasim 0.7.4, as question 6 of the plan says and after the template ([check](docs/notes/kirimasim-0.7.4.md)), and the checks passed on both systems [with it too](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52041857281). The scripts and shared parts are otherwise those of `4f01bf7`: the later changes of the template have not been taken in.

D1 is written. On 2026-12-27 the maintainer compared the numbers of section 5.3 with the two documents that it names, read the specification, the item table and the plan workbook, and approved all three as they were at `b02cb0d`. Later that day `9a5051e` changed 24 texts of the specification, 18 requirements, 35 items, one note, and 5 rows and the scope of the plan workbook. They have the status `draft` and need a new approval. No number in the tables of section 5.3 and no reset value has changed. D1 consists of:

- version 1.0 of the specification in Word, in [English](docs/dut/ddr_mc_spec.docx) and [Japanese](docs/dut/ddr_mc_spec.ja.docx), and its text in `vplan/`;
- the [sources](docs/notes/d1-sources.md) of its numbers;
- the [register description](rtl/regs/ddr_mc_regs.toml) with 23 registers, and the four kinds of files that `scripts/gen_regs.py` makes from it. The simulation `regs_limits` writes each field at and beside its limits;
- the item table [vplan/ddr_mc_items.xlsx](vplan/ddr_mc_items.xlsx): 167 requirements and 112 items, 33 of them with the priority 1. The specification leaves no text without a quote or a note, and there is no open question;
- the plan workbook [vplan/ddr_mc_plan.xlsx](vplan/ddr_mc_plan.xlsx): 21 rows of strategy, 15 criteria, 12 risks and 37 tasks in 12 weeks.

`dv.py vplan check` has no error and no warning. [The profile tests](tests/test_ddr_spec.py) recalculate the waits, settings and mode words of section 5.3 and compare the reset values. In the rows that wait for approval, look first at the active-low mask at the pins, both TRC paths, the refresh windows across disable and re-enable, and the separate synthetic tests in the workbooks.

### What the specification decides

The plan had left these points open:

| Point | Decision | Section |
| --- | --- | --- |
| Device | One DDR4 SDRAM of 8 Gbit with 16 data pins: 2 bank groups of 4 banks, 1 GiB | 5.3, 5.4 |
| Bursts | INCR with 8 bytes in each beat, 1 to 256 beats. Every other burst gets SLVERR, and one outside the memory DECERR | 2.3, 6.2 |
| Writes | The response comes before the data is in the DRAM. Later reads see the data all the same | 2.3, 5.5 |
| Order | Requests to one line of 16 bytes keep their order. Others may pass, up to a number of times that a register sets. The plan had a limit of time, which the pins cannot show | 5.5, 5.6 |
| Refresh | Up to 7 refreshes may wait, so that two REFRESH commands stay less than 9 intervals apart | 5.8 |
| Start | Software sends each command through a register that also holds the wait after it | 5.2, 5.3 |
| Left out | Auto precharge, burst chop, self-refresh, power-down, short calibration, termination, parity, CRC and data bus inversion | 2.4, 5.3 |
| Performance | Six limits. They began as estimates, and the RTL of D2 [keeps them](docs/notes/d2-rtl.md#performance) | 7.2, 10.1 |

## Next work

1. Codex looks at the corrections of D2 ([request](docs/notes/d2-review-request.md#the-second-look)). The maintainer then decides about D2 and the rows of the plan workbook. The [questions](#questions-for-the-maintainer) 19 and 20 of the review are best answered before D4 begins, since the sessions of D4 have only the specification.
2. Do D3 and D4, which do not wait for each other. The model of the DRAM and `ddr_rules` of D4 each need another session of their own ([rules](AGENTS.md#who-may-see-what)). These two sessions read neither `rtl/` nor `tests/sims/mc/`, nor the record, the review request and the review of D2. The session of D0 and D1 may do only D3.
3. When the release after kirimasim 0.7.4 is there, run `d0_gaps` with it: gap 1 should have gone.

## After a change of a Word or Excel file

Write to a workbook only while Excel has it closed. Word and Excel put the name of a person into a file that they save, and the check `content` refuses such a file.

| Changed | Run, in this order |
| --- | --- |
| The specification | `python3 scripts/dv.py vplan extract docs/dut/ddr_mc_spec.docx`, `python3 scripts/dv.py vplan registers`, then what the next row has |
| The register description | `python3 scripts/gen_regs.py rtl/regs/ddr_mc_regs.toml`, the register tables of both Word files by hand, then as above |
| The item table | `python3 scripts/dv.py vplan sources`, `python3 scripts/dv.py vplan check`, `python3 scripts/dv.py vplan export` |
| The plan workbook | `python3 scripts/dv.py vplan check`, `python3 scripts/dv.py vplan export` |

## Where the tools are

- kirimasim 0.7.4 is pinned, as in the template: the release archives for Linux x86-64 and macOS arm64. The variable `KIRIMASIM` names the executable.
- kirimasim-regress at the commit of [tools.lock.json](tools.lock.json), in the directory that `KIRIMA_TOOLS` names. The commands `vplan check` and `vplan export` need it.
- UVM 2020.3.2 comes with `python3 scripts/dv.py fetch-uvm`. The trials with UVM pass on Linux and macOS in CI, and on a Mac by hand.
- Both formal checkers and kirimasim-unr, at the commits of [tools.lock.json](tools.lock.json), in the directory that `KIRIMA_TOOLS` names. The [guide](docs/guide/formal-tools.md) says how to build them. The checks `formal` and `unr` need them.

## Questions for the maintainer

- Point 19 of the [review of D2](docs/notes/review-d2.md#findings): when does a request begin to wait? Section 1.4 says from when the block takes it, which can mean the handshake at the port or the place in the queue inside. A bench can only see the first. Section 5.8 counts the 40 cycles until a REFRESH from it. Recommended: a read request waits from the handshake of its address, a write request from the handshake of the last beat of its line. The RTL keeps section 5.8 in both readings and stays as it is. The specification needs one row changed.
- Point 20 of the review: software may change `TRFC` while the block is idle. Which value holds for the last REFRESH before that? Recommended: the value at the time of that REFRESH, as in the RTL, since the block has waited for it before it became idle. The specification needs one more sentence, and the RTL stays as it is. The other choice, the new value from the next enable on, needs a change of `mc_limits`.
- The approval of what `9a5051e` has changed in the specification, the item table and the plan workbook.
- The approval of the rows of the plan workbook that D2 has changed: 13 rows of strategy, which now say what was measured, 3 new ones for `mc_errlog`, `mc_stats` and `mc_sched_reset`, and the tasks T-02 to T-07. After the review 12 of the 16 rows of strategy have changed once more.
- The limits of section 7.2: leave them, or make them tighter now that they are measured. Recommended: leave them. The specification needs no change then, and the checks of D6 can still show a design that has become slower.
- The risks R-03 and R-07 of the plan workbook, which D2 has answered: close them, or leave them open. Recommended: leave them open until Codex has looked at the corrections.
- Of the three [gaps of kirimasim](docs/notes/d0-trials.md#gaps) that D0 has found, kirimasim has an issue for gaps 1 and 3. Gap 2 is not filed. Recommended: only after somebody has read the clauses of the standard.

## Not confirmed

The [plan](docs/ddr/PLAN.md#not-confirmed) and the [record of D0](docs/notes/d0-trials.md#not-confirmed) list what is not confirmed about the project. Beyond that:

| What | How to check it |
| --- | --- |
| The Word files and the workbooks in Word and Excel. LibreOffice shows them right | Open them once |
| The half day in each week that the plan workbook takes for the maintainer, and all other estimates of effort | The maintainer corrects the sheet `team` |
