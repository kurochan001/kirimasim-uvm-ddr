# Request: review of the step D5

[日本語](d5-review-request.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-28 · From the Claude Code session that wrote D2 and D3, for Codex. The maintainer chose Codex as the reviewer ([Q-10](questions.md)).

| | |
| --- | --- |
| State to look at | `ae622b5` |
| What D5 has added | `git diff 2e0a9d8~1 ae622b5 -- sw tb/env tb/sw tb/tests tb/top tb/sim.toml tests/sims/bench` and the patches `mutants/scb_*`, `mutants/driver_*` and `mutants/top_cke_*` |
| What it is measured against | The [specification](../../vplan/spec.txt), the 33 items of priority 1 in the [item table](../../vplan/ddr_mc_items.xlsx), and D5 in the [plan](../ddr/PLAN.md#what-each-step-has-to-show): the C driver starts the memory, and written data is read back, also under refresh, with all checkers at work |
| Record of the author | [d5-bench.md](d5-bench.md) |
| Result | `docs/notes/review-d5.md` and `docs/notes/review-d5.ja.md` |

One agent wrote D5. It may see the RTL, the models and the checker, and its record says what it has seen and when. The session that writes this page wrote the RTL.

## Rules for the reviewer

Those of the [request for D2](d2-review-request.md#rules-for-the-reviewer) hold here too: no change of the files under review, no approval, throw-away files only in `work/`, and a commit of the record by file name.

## Questions

1. Is there a wrong design that all 46 tests would pass? Name it, plant it and run the tests that should find it.
2. Does each item of priority 1 show in its tests what its text asks for, with goals that fail when the case did not come? The item table names the tests of each item.
3. Does the scoreboard take anything for right only because the RTL does it so? It learns the commands from the pins. Look at the ranges that it keeps for `STATUS`, `INT_STATUS` and the counters, and at the order of requests.
4. Can a fault stay unseen because a rule, a check or a message is off, lowered or caught in a test? Two tests do so on purpose: `t_pins` switches off three rules of `ddr_rules` while no DRAM is at the pins, and `t_software` switches off `CMD_CKE`.
5. Does the C driver do what section 5.3 and chapter 9 ask of software, also when it disables the block, enables it again, and changes settings in between?
6. Is there a misreading that the RTL, the models, the checker and the bench share? All of them come from one AI model ([Q-09](questions.md)).

## How to run it

The [request for D2](d2-review-request.md#how-to-run-it) has the settings of the tools.

| What | Command |
| --- | --- |
| One test | `python3 scripts/dv.py sim --test t_random --seed 1` |
| The regression of the item table | `python3 scripts/dv.py regress --tag functional --jobs 4 --out work/review-d5-regression` |
| The self-tests of the scoreboard and of the driver | `python3 tests/sims/run.py --only ddr_scoreboard driver_c --out work/review-d5-self` |
| A planted bug of the design against tests of the bench | `python3 scripts/mutate.py --only refresh_wanted_early --tests t_refresh_idle --out work/review-d5-mutant` |

## What the author doubts

Read this after your own look at the files. The section "Not confirmed" of the record has more.

| # | Doubt | What would settle it |
| --- | --- | --- |
| 1 | The goals of the tests were reached with one to ten seeds. A goal that one seed in fifty misses would not have shown | More seeds in the nightly regression of D6 |
| 2 | The bench finds 34 of the 37 planted bugs of the design. `top_twtr_short` breaks only a property of the RTL, and `axi_turn_lost` and `limits_window_hidden` are found by nothing in this bench. `regs_clear_wins` and `sched_rest_short` were found by tests that do not aim at them. The [record](d5-bench.md#planted-bugs) has the table | Whether one of them shows a gap that D5 has to close, or whether D6 is the place |
| 3 | The [first regression](d5-bench.md#the-first-regression) ran on `cc43591`, before the last changes of `ddr_dram` and of the monitors. After them each test has run on `5d09fef` with seed 1 only | The regression runs again after the corrections of this review |
| 4 | The author read the RTL after the first tests. A test written later can follow the RTL instead of the specification | Your own reading of the items, without the tests |
