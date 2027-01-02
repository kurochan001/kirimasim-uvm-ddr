# Request: review of the step D6

[日本語](d6-review-request.ja.md) · This English text is the main version; where the two differ, this text holds.

2027-01-02 · From the Claude Code session that wrote D2 and D3 and leads D6, for Codex. The maintainer chose Codex as the reviewer ([Q-10](questions.md)).

| | |
| --- | --- |
| State to look at | `6dcadf2` |
| What D6 has added | `git diff f0ef327 6dcadf2 -- rtl tb regress tests/sims docs/strategy mutants`, and the lock of the builds in `scripts/sim.py`. 84 of the planted bugs are new |
| What it is measured against | The [specification](../../vplan/spec.txt), the items of the priorities 2 and 3 in the [item table](../../vplan/ddr_mc_items.xlsx), and D6 in the [plan](../ddr/PLAN.md#what-each-step-has-to-show) |
| Records of the authors | [Registers](d6-registers.md), [traffic](d6-traffic.md), [coverage](d6-coverage.md), [open points](d6-unreached.md), and the [record of the step](d6.md) |
| Result | `docs/notes/review-d6.md` and `docs/notes/review-d6.ja.md` |

Three sessions of the bench wrote most of it. They may see the RTL, the models and the checker, and none has reviewed the work of another one. The session that writes this page wrote the RTL, the sorting of the open points and the last part of `t_set_and_clear`.

The covers of the limits, `tests/sims/limit_covers.py` and `tests/sims/mc/tb_mc_limit_covers.sv`, have a [review of their own](review-d6-rtl.md). The corrections of its findings 6 to 9 still wait for another look.

## Rules for the reviewer

Those of the [request for D2](d2-review-request.md#rules-for-the-reviewer) hold here too: no change of the files under review, no approval, throw-away files only in `work/`, and a commit of the record by file name.

A finding about the models of the DRAM and the PHY, the monitors or `ddr_rules` goes into files of its own, `docs/notes/review-d6-models.md` and `docs/notes/review-d6-models.ja.md`. The session that wrote the RTL reads `review-d6.md` and may not read those ([rules](../../AGENTS.md#who-may-see-what)).

## Questions

1. Does each item show in its tests what its text asks for, with goals that fail when the case did not come? The row of ACC-01 asked for two of three bits and its test did so too, and nobody saw it until the coverage was sorted. Is there another item like it?
2. Is there a wrong design that the whole regression would pass? Name it, plant it, and run the tests that should find it.
3. Can a check be off when it matters? Some new assertions rest while a test sets a counter or lets software send close REFRESH commands. The signals for this are in [ddr_mc_probe.sv](../../tb/env/ddr_mc_probe.sv).
4. Do the covergroups count a case only when it really came? A bin that is hit for the wrong reason hides a hole.
5. Are the reasons in [d6-unreached](d6-unreached.md#what-cannot-be-reached) right, and do the three proofs ask the right question? Look above all at the assumptions of the script.
6. Do the limits and the measurements of PERF-01 to PERF-05 say what section 7.2 says?

## How to run it

The [request for D2](d2-review-request.md#how-to-run-it) has the settings of the tools. kirimasim is 0.7.6 now.

| What | Command |
| --- | --- |
| One test, with its coverage | `python3 scripts/dv.py sim --test t_set_and_clear --seed 1 --cov` |
| The regression of the item table | `python3 scripts/dv.py regress --tag functional --evidence --jobs 10 --out work/review-d6-regression` |
| A planted bug against tests of the bench | `python3 scripts/mutate.py --only regs_late_clear_wins --tests t_set_and_clear --seeds 5 --out work/review-d6-mutant` |
| The proofs about the open points | `python3 docs/notes/d6-unreached/prove.py --out work/review-d6-unreached` |

With 11 jobs on a Mac with 18 processors the regression took 12 minutes.

## What the author doubts

Read this after your own look at the files. The sections "Not confirmed" of the records have more.

| # | Doubt | What would settle it |
| --- | --- | --- |
| 1 | A scheduler that never lets a request pass another keeps every limit of section 7.2. Only `t_passes` finds it | Whether the items or the limits should ask for more |
| 2 | `limits_window_hidden` is not found by the test of LIM-06. After an enable the next ACTIVATE came too late for it | Traffic that comes sooner after the enable, or an argument that no traffic does |
| 3 | Groups 4 to 8 of the open points rest on reading the code, and not on a proof | Your own reading of these lines |
| 4 | `t_latencies` uses CL 24 with CWL 16, and CL 22 with CWL 18. Section 4.3 allows the values, but perhaps no device allows them at one speed | The public documents that section 5.3 names |
| 5 | The author of the last part of `t_set_and_clear` wrote the RTL. It takes the cycle of the event from the sections 5.8 and 5.9, and a change of the design could still have led the hand | Your own reading of 4.1, 5.8 and 5.9 against this test |
| 6 | Most tests have run with the seeds 1 to 5 | The nightly regression |
