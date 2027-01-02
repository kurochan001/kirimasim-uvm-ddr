# kirimasim-uvm-ddr handoff

[日本語](HANDOFF.ja.md) · This English text is the main version; where the two differ, this text holds.

2027-01-02 · For Claude Code and Codex

What the next person or assistant has to know. Keep it short, and change it when the work moves on.

On 2026-12-30 the [native pin changed](docs/notes/native-597689a.md). Both checkers take all eleven targets. The whole-controller contract experiment is outside sign-off.

## Where the work stands

| Step | Content | State | Record |
| --- | --- | --- | --- |
| D0 | The repository and the trials | Done | [Trials](docs/notes/d0-trials.md) |
| D1 | Specification, registers, item table, plan workbook | Done, approved | [Sources](docs/notes/d1-sources.md), [questions](docs/notes/questions.md) |
| D2 | The RTL, its simulations and formal targets | Done | [Record](docs/notes/d2-rtl.md), [review](docs/notes/review-d2.md) |
| D3 | The agent `axi4_mgr` | Done | [Record](docs/notes/d3-axi4-mgr.md), [review](docs/notes/review-d3.md) |
| D4 | The models of the DRAM and the PHY, the checker `ddr_rules` | Done | [Models](docs/notes/d4-model.md), [checker](docs/notes/d4-rules.md), [review](docs/notes/review-d4.md) |
| D5 | The UVM bench, the C driver, 48 tests for the 33 items of priority 1 and four of priority 2 | Done | [Record](docs/notes/d5-bench.md), [review](docs/notes/review-d5.md) |
| D6 | Coverage and random traffic | In work since 2026-12-29 | [Handoff](docs/notes/d6-handoff.md), [record](docs/notes/d6.md), [review](docs/notes/review-d6-rtl.md) |
| D7 to D10 | The slot, the chip top, LiteDRAM, the sign-off | Not begun. Each needs a go | [Steps of the plan](docs/ddr/PLAN.md#steps) |

On 2026-12-27 the maintainer took the recommended answer to each of the eight [questions of the plan](docs/ddr/PLAN.md#questions-and-answers) and gave the go for the steps D0 and D1, and later that day for D2, D3 and D4. On 2026-12-28 the maintainer gave the go for D5, before the acceptance of D2 to D4. On 2026-12-29 the maintainer decided that D2, D3 and D4 are done, and later that day D5, and gave the go for the move to kirimasim 0.7.5, and in the afternoon for D6. The steps D7 to D10 each need a go of their own. On 2026-12-28 the maintainer took the recommended answers to the points 19 and 20 of the review of D2, and approved in advance the choices that the session of D2 recommends while it goes on by itself.

D2 is done. Codex has [reviewed](docs/notes/review-d2.md) it, and its session has corrected what the review found: one fault of the design, which could keep read bursts waiting for ever, and 17 weak checks. Later looks on 2026-12-28 found no new fault of the design and 18 more points of the checks, which are corrected too. On the same day the bench of D5 found a [second fault of the design](docs/notes/d2-rtl.md#a-fault-that-the-bench-of-d5-found): `TFAW` did not hold over a quick disable and enable. It is corrected. Codex has looked at these corrections, and no point is open. The [record](docs/notes/d2-rtl.md) has the blocks, the choices, the results, the corrections and what is not confirmed. In short:

- 12 files of RTL in [rtl/](rtl/), beside the registers;
- 11 formal targets, which pass;
- 38 planted bugs, which the simulations find. 20 of them also break a property;
- a simulation of each small block and of the whole design with random inputs, `mc_*` and `ddr_mc_*`. They are no UVM bench;
- the first measurement of section 7.2: every limit holds.

D3 is done: the agent [axi4_mgr](tb/agents/axi4_mgr/axi4_mgr_agent_pkg.sv), which plays the masters on the AXI4 port. Its [record](docs/notes/d3-axi4-mgr.md) has the choices and the results. The self-test passes, and 24 planted faults are found. Codex has [looked at it](docs/notes/review-d3.md) five times, with 13 findings about the bench and four about the script for planted bugs, which are corrected. Its last look at these corrections found nothing more.

D4 is done. Two sessions that did not see the RTL wrote it: the models of the DRAM and of the PHY ([record](docs/notes/d4-model.md)), and the monitors with the checker `ddr_rules` ([record](docs/notes/d4-rules.md)), all in [tb/ddr/](tb/ddr/). Codex has [reviewed](docs/notes/review-d4.md) it. The two sessions have corrected what it found, each with its own part of the findings. On 2026-12-28 Codex has looked at the models seven times and at the monitors and the checker six times. All its points are corrected, and no point is open. The answers to Q-32 to Q-38 and Q-40 are in their files. The session of D2 has read neither the files nor this review.

D5 is done: the environment in `tb/env/`, the C driver in `tb/sw/`, the tests in `tb/tests/` and the top in `tb/top/`. Its sessions may see the RTL, the models and the checker. [tb/sim.toml](tb/sim.toml) had 48 tests at the end of D5, and `python3 scripts/dv.py sim --test t_random --seed 1` runs one. They cover the items of priority 1, and the item table names them. The planted bugs `scb_*`, `top_cke_*` and `driver_cwl_high` try the bench. Codex has [reviewed](docs/notes/review-d5.md) it, with 15 points and no fault of the RTL. All are corrected, the last ones by a session of Codex that did not write the review, and no point is open. The functional regression passed on `de4df7e` with 107 simulations, and all checks passed on macOS ([record](docs/notes/d5-bench.md#functional-regression-on-de4df7e)). All jobs of [CI on `bc769e4`](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52359724992) passed, on Ubuntu too. There the planted bugs took 62 minutes, and 37 in a later run. The check has a limit of 80 and the job one of 90, so since D6 has begun two jobs have shared it, and three since 2027-01-02.

D6 is in work. Since 2027-01-02 every one of the 112 items has a test, a formal target or an accepted review, and all twelve planted bugs of the plan are in `main`. The points of the coverage that stay open are [sorted](docs/notes/d6-unreached.md). Still to do are three nightly runs in a row and the review by another session. The [record](docs/notes/d6.md) has the results, and the [handoff](docs/notes/d6-handoff.md) says what comes next and what waits for the maintainer.

D0 is done:

- this repository, made with `dv.py create` from the template at `4f01bf7`, with every rule of [project.toml](project.toml) switched on;
- version 2 of the [plan](docs/ddr/PLAN.md), which moved here from the template;
- three [trials](docs/notes/d0-trials.md): the pins, the content of the DRAM in pages, and assertions with two clocks. The check `sims` runs short forms of them, `d0_pins`, `d0_pages`, `d0_two_clocks` and `d0_gaps`.

The repository is public since 2026-12-29. A rule of GitHub refuses a forced push to `main`, and faults of security can be reported in private.

The checks passed in the first [run of CI](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52024700983) on ubuntu-24.04 and macos-26, with UVM 2020.3.2 and kirimasim 0.7.1. On 2026-12-27 the project moved to kirimasim 0.7.4, as question 6 of the plan says and after the template ([check](docs/notes/kirimasim-0.7.4.md)), and the checks passed on both systems [with it too](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52041857281). On 2026-12-29 it moved to [0.7.5](docs/notes/kirimasim-0.7.5.md), and the checks passed on both systems [with that too](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52455712774). On 2027-01-02 it moved to [0.7.6](docs/notes/kirimasim-0.7.6.md), and every run of the regression gave the same result as with 0.7.5 on macOS. The scripts and shared parts are otherwise those of `4f01bf7`: the later changes of the template have not been taken in.

D1 is done. On 2026-12-27 the maintainer compared the numbers of section 5.3 with the two documents that it names, read the specification, the item table and the plan workbook, and approved all three as they were at `b02cb0d`. On 2026-12-29 the maintainer approved everything that had changed since (A-01 to A-03 of the [questions](docs/notes/questions.md#what-waits-for-somebody-to-read-it)): 37 texts of the specification, 23 requirements, 59 items, four notes, and 29 rows of the plan workbook. No number in the tables of section 5.3 and no reset value was among them. No row was a `draft` then, and a row that changes needs a new approval. D1 consists of:

- version 1.0 of the specification in Word, in [English](docs/dut/ddr_mc_spec.docx) and [Japanese](docs/dut/ddr_mc_spec.ja.docx), and its text in `vplan/`;
- the [sources](docs/notes/d1-sources.md) of its numbers;
- the [register description](rtl/regs/ddr_mc_regs.toml) with 23 registers, and the four kinds of files that `scripts/gen_regs.py` makes from it. The simulation `regs_limits` writes each field at and beside its limits;
- the item table [vplan/ddr_mc_items.xlsx](vplan/ddr_mc_items.xlsx): 172 requirements and 112 items, 33 of them with the priority 1. The rows that D6 has changed are `draft` again and wait for an approval. The specification leaves no text without a quote or a note, and there is no open question;
- the plan workbook [vplan/ddr_mc_plan.xlsx](vplan/ddr_mc_plan.xlsx): 21 rows of strategy, 15 criteria, 12 risks and 37 tasks in 12 weeks.

`dv.py vplan check` has no error and no warning. [The profile tests](tests/test_ddr_spec.py) recalculate the waits, settings and mode words of section 5.3 and compare the reset values.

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

1. When the bench finds a fault in the models or the checker, the session of that part corrects it. The two sessions of D4 stay apart ([rules](AGENTS.md#who-may-see-what)): they read neither `rtl/` nor `tests/sims/mc/`, nor the record, the review request and the review of D2, nor the figures `mc_*` in `docs/diagrams/` and their reviews `review-diagrams` and `review-schematics`, nor each other's files. The session of D0 and D1 does neither part of D4.
2. D6 goes on as its [handoff](docs/notes/d6-handoff.md) says: the nightly regression, the review of its parts, and the decision of the maintainer about the [points that nothing reaches](docs/notes/d6-unreached.md). The session of D2 leads the step, and still reads neither the models nor the checker. kirimasim-unr [works with 0.7.5](docs/notes/kirimasim-0.7.5.md#kirimasim-unr-with-075), except on a block with a failing assertion.

## After a change of a Word or Excel file

Write to a workbook only while Excel has it closed. Word and Excel put the name of a person into a file that they save, and the check `content` refuses such a file.

| Changed | Run, in this order |
| --- | --- |
| The specification | `python3 scripts/dv.py vplan extract docs/dut/ddr_mc_spec.docx`, `python3 scripts/dv.py vplan registers`, then what the next row has |
| The register description | `python3 scripts/gen_regs.py rtl/regs/ddr_mc_regs.toml`, the register tables of both Word files by hand, then as above |
| The item table | `python3 scripts/dv.py vplan sources`, `python3 scripts/dv.py vplan check`, `python3 scripts/dv.py vplan export` |
| The plan workbook | `python3 scripts/dv.py vplan check`, `python3 scripts/dv.py vplan export` |

## Where the tools are

- kirimasim 0.7.6 is pinned: the release archives for Linux x86-64 and macOS arm64. The variable `KIRIMASIM` names the executable.
- kirimasim-regress at the commit of [tools.lock.json](tools.lock.json), in the directory that `KIRIMA_TOOLS` names. The commands `vplan check` and `vplan export` need it.
- UVM 2020.3.2 comes with `python3 scripts/dv.py fetch-uvm`. The trials with UVM pass on Linux and macOS in CI, and on a Mac by hand.
- Both formal checkers and kirimasim-unr, at the commits of [tools.lock.json](tools.lock.json), in the directory that `KIRIMA_TOOLS` names. The [guide](docs/guide/formal-tools.md) says how to build them. The checks `formal` and `unr` need them.
- kirimasim-vscode at the commit of [tools.lock.json](tools.lock.json), in the same directory, and Node.js. Only `scripts/schematic.py` needs them, to draw the [schematics](docs/notes/d2-rtl.md#schematics) again after a change of the RTL. That section has the commands. The check of the schematics needs neither.

## Questions for the maintainer

They stand in [one document](docs/notes/questions.md), each with a recommended answer. Q-01 to Q-41 are answered. Nothing of its last section, A-01 to A-04, is left.

## Not confirmed

The [plan](docs/ddr/PLAN.md#not-confirmed) and the [record of D0](docs/notes/d0-trials.md#not-confirmed) list what is not confirmed about the project. Beyond that:

| What | How to check it |
| --- | --- |
| The Word files and the workbooks in Word and Excel. LibreOffice shows them right | Open them once |
| The half day in each week that the plan workbook takes for the maintainer, and all other estimates of effort | The maintainer corrects the sheet `team` |
