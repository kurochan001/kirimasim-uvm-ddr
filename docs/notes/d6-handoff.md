# D6: handoff

[日本語](d6-handoff.ja.md) · This English text is the main version; where the two differ, this text holds.

2027-01-02 · From the Claude Code session that wrote D2 and D3 and leads D6. The first version of this handoff is of 2026-12-29. The maintainer let D6 go on on 2027-01-02.

The rules are in [AGENTS.md](../../AGENTS.md), and the state of the whole project is in [HANDOFF.md](../../HANDOFF.md). The step D6 has its go. It is not done.

## State

Every part is joined in `main`. The sessions of the bench have finished, and their local branches are not needed any more.

| Part | Record | State |
| --- | --- | --- |
| Registers, enable, start, parameters: 24 items | [d6-registers](d6-registers.md) | Joined on 2026-12-29 |
| Traffic, order, limits, refresh, performance: 23 items | [d6-traffic](d6-traffic.md) | Joined on 2027-01-02 |
| Covergroups and assertions: 20 items | [d6-coverage](d6-coverage.md) | Joined on 2027-01-02 |
| Formal properties: 6 items | [d6](d6.md#items-that-rest-on-a-formal-target) | All passed on 2026-12-29 |
| PORT-01, CLK-01 | [d6](d6.md#review-results-on-2026-12-29) | The maintainer accepted both |

| Priority | Items | With a test | Accepted by review | Open |
| --- | --- | --- | --- | --- |
| 1 | 33 | 33 | 0 | 0 |
| 2 and 3 | 79 | 77 | 2 | 0 |

An item with a test has not passed for that reason alone. The [record](d6.md#the-regression-after-the-join) has the results of the whole regression.

No test of D6 has found a fault in the function of the RTL. One error message was corrected: a wrong `QDEPTH` now gives one error in place of 40.

## Next work

1. Another look at the findings 6 to 9 of the [review](review-d6-rtl.md#third-look-at-lim-07-and-cmd-06). They are corrected since 2027-01-02, in `tests/sims/limit_covers.py`, `tests/sims/mc/tb_mc_limit_covers.sv` and `tests/sims/sims_ddr_mc.py`. Codex has been asked.
2. Move to kirimasim 0.7.6, which the maintainer has approved. Two gaps that `tests/sims/gaps` expects are gone in it, so these expectations change in a commit of their own. Then run everything again.
3. Look at the time of the three jobs of CI that share the planted bugs. The check has a limit of 80 minutes.
4. Review the coverage (T-25), and write down what cannot be reached (T-27). For some points of the RTL there is no proof yet.
5. Switch the nightly regression on, with the repository variable `NIGHTLY` at `on`, and let three runs in a row pass with new seeds on an unchanged RTL (T-28).
6. Have another session review the parts of D6. The sessions of the bench have reviewed nothing of each other.
7. Stop, and report to the maintainer, who then looks at all `draft` rows. D7 needs a go of its own.

## Waits for the maintainer

| Subject | Question | Recommended |
| --- | --- | --- |
| LIM-04 | The item also asks for PRECHARGE to MRS or ZQCL exactly at TRP at the pins. That cannot happen: TRP of the device is 11 or 17 clocks, and two commands of software are a multiple of 4 apart ([record](d6-coverage.md#bins-and-covers-that-cannot-be-reached)) | Leave this case out of the target, as the 50 bins |

## Maintainer decisions on 2026-12-29

| Subject | Decision |
| --- | --- |
| PORT-01 and CLK-01 | Both passed by review |
| 50 unreachable bins | Exclude only the [listed bins](d6.md#coverage-exclusions) from the targets. Check the reasons again when the design changes |
| STAT-02 | The item table now asks for READ, WRITE and ACTIVATE each in two consecutive cycles, and two REFRESH commands exactly 16 cycles apart while the DRAM runs |
| LIM-06 | The old TRFC keeps the block busy (5.1#8). Change TRFC as soon as `STATUS.BUSY` is 0 and re-enable immediately. For a greater TRFC, still re-enable within the new interval measured from the last REFRESH |
| kirimasim-unr | Filed [issue #9](https://github.com/kurochan001/kirimasim-unr/issues/9) with a reproducer for `REPLAY_FAILED` and results for kirimasim 0.7.4 and 0.7.5 |
| Changed rows | The maintainer will review all `draft` rows together at the end of D6. This includes STAT-02 and LIM-06 in the [item table](../../vplan/ddr_mc_items.xlsx) at `d3dbdb9` |

## Who may correct what

- The session that wrote the RTL reads neither the models nor the checker ([rules](../../AGENTS.md#who-may-see-what)), nor `mutants/phy_activate_early.patch`, which shows code of a model.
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
| The tests that joined on 2027-01-02, on Linux | The next run of CI on `main` |
| Whether a real device allows the pairs of CL and CWL that `t_latencies` uses, 24 with 16 and 22 with 18, at one speed | Compare them with the public documents that section 5.3 of the specification names |
| The covers of the limits in kirimasim-formal-native. In its time it reaches all but the four of `TRFC`, which kirimasim-formal alone reaches | More time for `mc_limits` in [blocks.toml](../strategy/blocks.toml) |
