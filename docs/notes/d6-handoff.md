# D6: handoff

[日本語](d6-handoff.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-29 · From the Claude Code session that wrote D2 and D3 and leads D6. The maintainer asked for this handoff, because the account of that session is close to its usage limit.

The rules are in [AGENTS.md](../../AGENTS.md), and the state of the whole project is in [HANDOFF.md](../../HANDOFF.md). The step D6 has its go. It is not done.

## State

| What | Where |
| --- | --- |
| Finished and joined | `main`. It was pushed only after every check of `tools/local_ci.py` had passed on macOS, except `unr` and `init`, which have nothing to check. That is no pass for these two |
| Tests of traffic, order, limits, refresh and performance | The local branch `d6-traffic` (`51ed51a`). Not finished, not pushed |
| Covergroups and assertions | The local branch `d6-coverage` (`baa96ec`). Nearly finished, not pushed |
| What the two sessions left | `work/d6/traffic-handoff.md` and `work/d6/coverage-handoff.md`, on this machine only. They have the state of each item, the results of the planted bugs and the next steps |
| Rows for the item table | `work/d6/traffic-items.toml`, `work/d6/coverage-items.toml`, also on this machine only |

Both branches begin at `fe77539`, which has the same files as `7a70b82`. All sessions have stopped, and nothing runs in the background.

## The 112 items

| Priority | Items | With a test in `main` | Accepted by review | Open |
| --- | --- | --- | --- | --- |
| 1 | 33 | 33 | 0 | 0 |
| 2 and 3 | 79 | 34 | 2 | 43 |

Of the 43 open items, 23 belong to `d6-traffic` and 20 to `d6-coverage`. The count of 67 items with a test describes what is in `main`. The regression after integration is still pending.

| Part | State |
| --- | --- |
| Registers, enable, start, parameters: 24 items | In `main`, with [18 new tests](d6-registers.md). The seeds 1 to 5 pass, and 33 planted bugs are found |
| Formal properties: 6 items | In `main`. [All pass](d6.md#items-that-rest-on-a-formal-target) |
| `d6-traffic`: 23 items, and a stronger test of ORD-02 | 20 of the 23 have a test that passes. REF-03 and REF-06 have a test that has not run to its end. RND-01 is not written |
| `d6-coverage`: 20 items | 19 are shown. STAT-02 failed in the regression because its assertion was too strict. The assertion was corrected. The cover still counts long gaps as 16 cycles. The full regression is due after the correction |
| PORT-01, CLK-01 | The maintainer [accepted both](d6.md#review-results-on-2026-12-29) on 2026-12-29 |

No test of D6 has found a fault in the function of the RTL. One error message was corrected: a wrong `QDEPTH` now gives one error in place of 40.

## Next work

1. Correct the findings 6 to 9 of the [review](review-d6-rtl.md#third-look-at-lim-07-and-cmd-06). Codex found no discrepancy left in the covers of the limits, but four faults in the simulation `mc_limit_covers`, which checks them. It misses a wrong phase when two phases count equally often, it never tries sums that the registers cannot give, and it can report an error on correct covers in two cases. The files are `tests/sims/limit_covers.py`, `tests/sims/mc/tb_mc_limit_covers.sv` and `tests/sims/sims_ddr_mc.py`. Then ask for another look.
2. Correct the STAT-02 cover in `d6-coverage` as described below. Then join the branch with `git cherry-pick fe77539..d6-coverage`. `tb/sim.toml` and `tb/tests/ddr_mc_test_pkg.sv` conflict, because each session added its block at the end. Keep both.
3. Finish `d6-traffic` in the order of its handoff: the two refresh tests, their planted bugs, RND-01, the record. Then join it in the same way. It also conflicts with `d6-coverage` in `tb/env/ddr_mc_env.svh` and `tb/env/ddr_mc_env_pkg.sv`.
4. Enter the rows, with Excel closed: `python3 work/d6/enter_items.py work/d6/coverage-items.toml`, then what [HANDOFF.md](../../HANDOFF.md#after-a-change-of-a-word-or-excel-file) names. The same with `traffic-items.toml`. It has been tried with both files on a copy of the workbook. ORD-02 keeps its row. `tests/test_mutate.py` fails until the rows are there.
5. Add `t_same_lines`, the test of ORD-05, to the two rows of PAR-01 with the depths 4 and 16.
6. Run the regression on the joined state: `python3 scripts/dv.py regress --tag functional --evidence --jobs 4`. Look at `e_stat_02` first.
7. Look at the time of the planted bugs in CI. Before D6 went on, the two jobs took 14 and 26 minutes on Ubuntu with 202 bugs. `main` has 242 now, and the branches add 30. The check has a limit of 80 minutes.
8. Review the coverage (T-25), and write down what cannot be reached (T-27).
9. Switch the nightly regression on, with the repository variable `NIGHTLY` at `on`, and let three runs in a row pass with new seeds on an unchanged RTL (T-28).
10. Have another session review the parts of D6. The sessions of the bench have reviewed nothing of each other.
11. Stop, and report to the maintainer. D7 needs a go of its own.

## Maintainer decisions on 2026-12-29

| Subject | Decision |
| --- | --- |
| PORT-01 and CLK-01 | Both passed by review |
| 50 unreachable bins | Exclude only the [listed bins](d6.md#coverage-exclusions) from the targets. Check the reasons again when the design changes |
| STAT-02 | The item table now asks for READ, WRITE and ACTIVATE each in two consecutive cycles, and two REFRESH commands exactly 16 cycles apart while the DRAM runs |
| LIM-06 | The old TRFC keeps the block busy (5.1#8). Change TRFC as soon as `STATUS.BUSY` is 0 and re-enable immediately. For a greater TRFC, still re-enable within the new interval measured from the last REFRESH |
| kirimasim-unr | Filed [issue #9](https://github.com/kurochan001/kirimasim-unr/issues/9) with a reproducer for `REPLAY_FAILED` and results for kirimasim 0.7.4 and 0.7.5 |
| Changed rows | The maintainer will review all `draft` rows together at the end of D6. This includes STAT-02 and LIM-06 in the [item table](../../vplan/ddr_mc_items.xlsx) at `d3dbdb9` |

## Checks before integration

- STAT-02. In `tb/env/ddr_mc_port_rules.sv` at `baa96ec`, `since_refresh` stops at 16. With the DRAM running, an isolated test of `cp_count_refreshes` counted gaps of 16, 17 and 64 cycles. Raising the cap to 17 in a copy kept only the 16-cycle hit. A gap of 15 still failed `ap_refreshes_apart`. Keep the cover comparison at 16 and check `e_stat_02` again in step 6.
- RTL session. Check the [width warnings](d6.md#review-results-on-2026-12-29) in `mc_limits` with Verilator. Only the copy used for the review has the wider constants.
- On a copy of the updated workbook, importing both sets of proposed rows kept the wording of STAT-02 and LIM-06. The three simulation items still missing from those files are REF-03, REF-06 and RND-01. Add their rows after step 3.

## Who may correct what

- The session that wrote the RTL reads neither the models nor the checker ([rules](../../AGENTS.md#who-may-see-what)), nor `mutants/phy_activate_early.patch` of `d6-coverage`, which shows code of a model.
- A session of the bench may read everything, but does not correct the RTL, the models or the checker. It writes a finding with a small reproduction.
- The full checks and the pushes to `main` were left to the Claude Code session. Another session pushes when the maintainer tells it so.

## What helps

- `bash work/handoff/full_check.sh <commit>` runs every check in a clean clone. `bash work/handoff/check_and_push.sh <commit>` does so too, pushes only when all passed, and then waits for CI.
- Do not change files of a clone while `scripts/mutate.py` or a build runs there. Both read the working tree.
- A planted bug may change one file only, that of its block. `tests/test_mutate.py` checks this.
- `limits_window_hidden` is not found by the test of LIM-06, in 5 seeds. After an enable, the next ACTIVATE came at least 76 clocks after the fourth one before it, and TFAW is at most 63. `mc_waits` finds the bug.

## Not confirmed

| What | How to check it |
| --- | --- |
| That `mc_limit_covers` finds a cover with a wrong phase, and one that counts sums that the registers cannot give | Step 1 above, with a planted bug for each |
| `9d58f73` on macOS in CI. The job `checks` never began, because GitHub had no machine for it. The five other jobs passed, and all checks passed on a Mac by hand | The next run of CI on `main` |
| The new tests on Linux | The same run |
| The older tests after the changes of the two branches in `tb/env/` | Step 6 above |
| The covers of the limits in kirimasim-formal-native. In its time it reaches all but the four of `TRFC`, which kirimasim-formal alone reaches | More time for `mc_limits` in [blocks.toml](../strategy/blocks.toml) |
