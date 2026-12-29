# D5: handoff to Codex

[日本語](d5-handoff.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-28 · From the Claude Code session that wrote D2 and D3 and led D4 and D5. The maintainer asked for this handoff, because the account of that session is close to its usage limit.

## Outcome on 2026-12-28

Two Codex sessions completed the [bench corrections](d5-bench.md) and the [independent review](review-d5.md#second-look-at-d5) under [Q-41](questions.md#how-the-work-goes-on). All 15 findings and the two additional cases for BAD-01 and INT-02 are resolved. The functional regression on `de4df7e` passed all 107 runs. The corrections include the work from `bbd14bf`. Leave the old branch as a record.

The maintainer still decides whether to accept D5. The move to kirimasim 0.7.5 follows acceptance. D6 needs a separate go. The rest of this page records the original handoff.

The rules are in [AGENTS.md](../../AGENTS.md), and the state of the whole project is in [HANDOFF.md](../../HANDOFF.md).

## State

| What | Where |
| --- | --- |
| Finished corrections of D5 | `main`, the commits `0ceaa13`, `4f2dff7`, `05bc20f` and `ae85d7f` |
| Unfinished corrections of D5 | The local branch `d5-review-wip`, one commit (`bbd14bf`) on top of `ae85d7f`. It is not pushed |
| Findings to correct | [Review of D5](review-d5.md), 14 points, none of them a fault of the RTL |
| Record of the author | [d5-bench.md](d5-bench.md). A draft of its section about the review is in the branch |
| Reviews of D2, D3 and D4 | No open point |

## The 14 points

| Point | State | What is missing |
| --- | --- | --- |
| 1 to 5 | Corrected | Another look |
| 6 | Code and tests are in `main` | The planted bugs `sw_interval_rounded` and `sw_interval_lost` are in the branch and have not been judged. Until they are, nothing shows that the new tests fail on the old behaviour |
| 7 | In the branch | The new `t_log` has passed with seed 1 only. The planted bug `top_log_addr_late` has not run |
| 8 to 13 | Open | Everything |
| 14 | Corrected. REF-01 and REF-07 name the runs that they need | Another look. Both rows are `draft` |
| Remarks on other rows | Open | BAD-01 with one beat at the last byte of the memory. INT-02 with the difference between reaching 9 and staying there |

LIM-06, ACC-01 and EN-05, and the planted bugs `axi_turn_lost`, `limits_window_hidden` and `top_twtr_short`, stay with D6, as the review says.

## What has run

The first two rows are reports of the agent that wrote D5.

| What | Result |
| --- | --- |
| The final files of `ae85d7f`: `t_bank_limits`, `t_rank_limits`, `t_limits` and `t_hand_over` with the seeds 1 to 4, `t_hand_over_2400` with 1 to 3 | 19 of 19 pass |
| All 48 tests with the seeds 1 and 2, before the last changes of the limit tests and of `t_hand_over` | 95 of 96 pass. `t_bank_limits` missed a goal with seed 1, which `05bc20f` corrects |
| The first regression, on `cc43591` | 105 of 105 pass |
| `t_hand_over`, `t_hand_over_2400`, `t_bank_limits` and `t_counters` on `ae85d7f` with seed 1, by the session that led D5 | 4 of 4 pass |
| All checks of `tools/local_ci.py` on `91237e2`, in a clean clone | All pass. `unr` and `init` have nothing to check, which is no pass |

## Next work

1. Begin with a new session of Codex. It corrects the bench, and the session that wrote the review looks at the corrections, also at those of Claude Code ([Q-41](questions.md#how-the-work-goes-on)). Nobody judges their own draft.
2. Finish the points 6 and 7 from the branch, then 8 to 13 and the two remarks. Each correction comes with a test or a planted bug that the old state misses. Take the draft of the record over, and correct its counts: they are still those of the first regression.
3. Have the corrections looked at, until no point is open.
4. Run `t_start_1600` once with `power_up_ns` at -1.
5. Run the regression on the last state: `python3 scripts/dv.py regress --tag functional --jobs 4 --out work/review-d5-final`. Then run all checks, and write both results into the record.
6. Stop, and report to the maintainer. D6 needs a go of its own. The move to kirimasim 0.7.5 comes after D5 and before D6 measures coverage ([Q-39](questions.md#decisions)).

## What the maintainer has allowed

- The go for D5 is given. D6 to D10 have none.
- The approval in advance of recommended choices was given for the absence on 2026-12-28 from 07:32 to 21:32 JST. It covers no later question.
- The full checks and the pushes to `main` were left to the Claude Code session. Codex pushes when the maintainer tells it so.
- A-01 to A-04 of the [questions](questions.md#what-waits-for-somebody-to-read-it) wait for the maintainer. `Reviewed by` stays empty until then.
- The internal error of kirimasim is reported as [issue 460](https://github.com/kurochan001/kirimasim/issues/460). That go was for this one issue.

## Who may correct what

- The bench of D5 may be written by a session that has seen the RTL, the models and the checker.
- A fault of the RTL, of the models or of the checker goes to a session that has not read the other parts ([rules](../../AGENTS.md#who-may-see-what)). The Codex session of the reviews has read all of them. The Claude Code session that wrote the RTL can go on with the RTL when its limit allows.

## What helps with the open points

- 8 and 9: take the samples at the handshakes of the ports. The scoreboard is 4 cycles behind.
- 9: ask for a debt of at least 5 when the traffic stops.
- 11: take the goals from the items of the AXI monitor.
- 7: the scoreboard compares ERR_ADDR exactly already. Only a read in the first cycle was missing.
- `scripts/mutate.py` gives one item 300 s. The two `sw_interval_*` bugs passed this limit on a busy Mac. A time-out is no result, so judge them while nothing else runs.
- kirimasim-regress refuses a test that stands in two rows of the item table. That is why the load runs moved from REF-07 to REF-01.
- `t_hand_over` runs with address map 1, where bit 4 of the address selects the bank group. The lines that compete need the same bit 4, or the reads end before three refreshes are put off.
- Software stops at 14 REFRESH in two intervals and leaves two for the block.

## Not confirmed

| What | How to check it |
| --- | --- |
| The planted bugs on Ubuntu. They failed in CI on `1a75205`, because three patches no longer fitted. `3125808` corrects the patches, but its CI was cancelled before it ran | The job `mutants` on ubuntu-24.04 in the newest run of CI on `main`. A new push cancels a run that has not ended |
| The two waits of the start in full | Step 4 above |
| Each of the four finished commits by itself. Only the last state was built | Not needed, unless somebody searches for a fault with `git bisect` |
| kirimasim 0.7.4 gives -1 for `longint'(value - low[31:0])` inside a function, where the agent of D5 expects 4294967295. `ddr_mc_count` avoids the expression with a variable of 32 bits | Read the clause on casts in IEEE 1800. On 2026-12-29 kirimasim 0.7.5 and Verilator 5.054 gave -1 too, so nothing is to be reported as it stands ([check](kirimasim-0.7.5.md#not-confirmed)) |
