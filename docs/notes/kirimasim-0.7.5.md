# Checking kirimasim 0.7.5

[日本語](kirimasim-0.7.5.ja.md) · This English text is the main version; where the two differ, this text holds.

Run on 2026-12-29 with kirimasim 0.7.5, UVM 2020.3.2 and kirimasim-regress ee3f6af.

On 2026-12-29 this project moved from 0.7.4 to [0.7.5](https://github.com/kurochan001/kirimasim/releases/tag/v0.7.5), after D5 and before the coverage of D6 ([Q-39](questions.md#decisions)). The template still has 0.7.4. The release binary and the source of the coverage merger come from commit `632a8c0b9fe9`. The complete hashes are in [tools.lock.json](../../tools.lock.json). The [check of 0.7.4](kirimasim-0.7.4.md) is the one before.

## What changed

| Area | What to know |
| --- | --- |
| Gaps of this project | [Gap 1 and gap 3](d0-trials.md#gaps) are gone, and gap 2 is as before. `d0_gaps` expects that now |
| Tool gaps of the template | The slices of G1 go into an open array. G3 and G25 are still refused, with the same messages ([tool gaps](tool-gaps.md)) |
| Workarounds | Those in the models and in the bench stay. They work with every version |
| Random values | The release notes say that some seeds give other values, where a constraint has signed and unsigned operands of different widths. No run of the regression shows this ([below](#results-on-macos-arm64)) |
| Coverage files | Each bin has its name in the file now. The identifier `design` at the top differs too, but it already does between two builds of one commit with 0.7.5, so it says nothing about the version. All else in the files of the regression is the same |
| Messages of failed assertions | They name the label of a concurrent assertion now. Two tools of the series do not know this form ([below](#the-label-in-the-messages)) |

## Results on macOS arm64

A Mac with 18 processors and Python 3.12. A session of Codex ran the checks of another commit with 0.7.4 at the same time, so the times say nothing about the speed of the versions.

| Check | Result |
| --- | --- |
| Release files | Both downloaded archives, Linux x86-64 and macOS arm64, matched the published SHA-256 sums. Both have run since then |
| `dv.py vplan check` | Both workbooks have no error and no warning. Only the version of the simulator changed in the sheet `environment` of the plan |
| `tests/sims/run.py` | All simulations but `d0_gaps` passed as they were. `d0_gaps` reported that two gaps have gone, as it should |
| The repaired constructs | The examples check their results now, and fail with 0.7.4. Variants that have to fail did fail. For gap 1 these are a first edge that counts twice, the other bit, a strobe 1 ns later, the falling edge and both edges. For gap 3 these are one page or one word that is written twice, and a third page. For G1 the CRC of two slices is that of a calculation in Python, and a run that a `$stop` ends is reported |
| [M0 trials](m0-probes.md) and [D0 trials](d0-trials.md) | All pass. The trial with two clocks reports each planted bug as often as with 0.7.4 |
| Functional regression | All 107 simulations passed on the first attempt. The RTL, the bench, the tests and the seeds were those of the [last regression with 0.7.4](d5-bench.md#functional-regression-on-de4df7e) |
| Comparison with 0.7.4, run by run | All 107 logs are the same, but for their first line, which names the version, and for paths. Each bin, each cover and each point of the code has the same count in every run |
| Coverage of all runs together | The same: lines 898 of 901, branches 565 of 568, toggles 15,866 of 16,772, covergroups 103 of 131, covers of the RTL 17 of 70 |
| Exact limits | `check_ddr_limits.py` passes: LIM-05 at both speeds, and 20 pairs for TRP_MRS at each speed |
| Planted bugs in the simulations | All 202 are found, with `tools/local_ci.py` on `d1a0805` |
| Formal targets | The 11 targets hold. On `d1a0805` none of the 20 planted bugs for the formal checkers was confirmed by the replay, and four of the nine trials of the harness failed, all for the reason below. With `scripts/replay_sim.py` all 20 are confirmed, and all trials pass with 0.7.5 and with 0.7.4. There are 14 of them since the [review](#the-review) |

## Results on Linux x86-64

On `371760e` every job of [CI](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52455712774) and [Formal](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52455712853) passed on ubuntu-24.04, and so did those of CI on macos-26. The planted bugs took 37 minutes on Ubuntu. CI runs the tests with the tag smoke, and not the whole functional regression.

## The label in the messages

When a concurrent assertion with a label and without an action fails, 0.7.4 writes `Assertion failed [kf_tb.dut @ 15000ps]`, and 0.7.5 `Assertion failed [kf_tb.dut.ap_order @ 15000ps]`. Runs of both versions show this. The [changelog](https://github.com/kurochan001/kirimasim/blob/v0.7.5/CHANGELOG.md) names the label in the messages of actions, under #402. It is the better message. Two tools look for the instance alone:

| Tool | What happens | What this project does |
| --- | --- | --- |
| `tools/replay.py` of kirimasim-formal-native, at the pinned `1cecfc1` and on `main` at `ea9a90e` | It confirms no counterexample of such an assertion: `could not confirm the labeled assertion at the requested edge`. The answers of the checkers are not affected, and an immediate assertion is confirmed as before. Filed as [#93](https://github.com/kurochan001/kirimasim-formal-native/issues/93) | [scripts/replay_sim.py](../../scripts/replay_sim.py) stands between the tool and kirimasim, and takes the label out of the messages of 0.7.5 |
| `kirimasim_unr/replay.py` of kirimasim-unr, at the pinned `c29566a` | It joins the scope and the label of the line, looks for `ap_order.ap_order`, and ends with `REPLAY_FAILED`. The [review](review-kirimasim-0.7.5.md) shows this on a small module, where replay completes with 0.7.4. Reported in [kirimasim-unr #9](https://github.com/kurochan001/kirimasim-unr/issues/9) on 2026-12-29 | Nothing is needed. The [trial of 2026-12-29](#kirimasim-unr-with-075) shows that only a block with a failing assertion is affected, and `dv.py formal` reports such a block by itself |

A message names a line, and not which check of the line failed. So the script goes by the whole statement. It takes the label out only for an assertion that has a label, has no action, and shares its lines with nothing but covers without an action. If another line with `assert property` fails, it ends the run, and nothing is confirmed. `simulator_messages.txt`, beside the files of the replay, keeps what the simulator wrote. The tool then judges the line, the instance, the time and the waveform as before.

## kirimasim-unr with 0.7.5

On 2026-12-29, at the start of D6, `dv.py unr` asked about every cover of the nine blocks that the tool takes. It took up to 139 s for a block.

| Answer | Points | Blocks |
| --- | ---: | --- |
| `REACHABLE`, replayed with kirimasim | 78 | `ddr_mc_regs`, `mc_map`, `mc_bank`, `mc_limits`, `mc_refresh`, `mc_errlog`, `mc_queue` with 1 and `mc_stats` with 1 |
| `INCONCLUSIVE` with `WITNESS_NEEDS_INITIAL_STATE` | 3 | `cp_wrap` of `mc_stats`, which needs 2<sup>32</sup> commands from a reset, and `cp_full` and `cp_from_middle` of `mc_queue`. `dv.py formal` reaches the three |
| `ERROR`, the known gap [G19](tool-gaps.md) | 2 | `sync_fifo` |
| Not taken: a block with others inside, or with a wrapper | - | `mc_sched`, `mc_sched_reset` |

A copy of `mc_errlog` got an assertion that fails on the way to both covers. Both points then ended with `ERROR` and `REPLAY_FAILED`, and the command with an error. So the new form of the message can cost an answer, but it cannot give a wrong one.

## The review

Codex has [reviewed](review-kirimasim-0.7.5.md) the move, with five points about the checks and this record. In a second look it found these corrected, and two more. The points 6 and 7 are corrected too, as its third look confirms. That look names two limits that remain, both for escaped names in the line of a property. With `assert` as a part of the name, such as `\assert.flag`, a counterexample stays unconfirmed. With `//` in the name, the text that `counterexample.txt` shows of the assertion ends too early. Neither confirmed anything wrongly, and no SystemVerilog file of this project has an escaped name.

| Point | Correction |
| --- | --- |
| 1. The example of gap 1 saw the number of edges alone | It checks the time of each edge, and the other bit of the net never rises. The example of gap 3 has a second word on one page too |
| 2. The trial of G1 did not see how a run ended | It asks for the normal end, for all three examples |
| 3. The files of the coverage differ in one more value | The row above says so |
| 4. The failure of an action could confirm the assertion of its line | The script goes by the whole statement, as said above. `tests/formal/run.py` has the example of the review and two controls. With the script of `72c48d7` the example fails there |
| 5. With 0.7.4 the script could take away the name of an instance | It reads the version from the result file, and leaves the messages of 0.7.4 as they are. `tests/formal/run.py` has an instance with the name of its assertion |
| 6. An escaped name such as `\ok);//` was read as brackets and a comment | The script takes such a name as one word. `tests/formal/run.py` has the example of the review, which failed before, and `tests/test_formal.py` has a plain assertion with such a name |
| 7. The example of gap 1 rounded the times to 1 ns | It compares them in ps. A strobe 1 ps earlier or later is reported |

## When changing the pin

1. Verify both archives. Update the version, tag, commit and hashes together in the lock file.
2. Update the setup step and the source checkout of each workflow. The workflow tests compare these with the lock.
3. With the plan workbook closed, run `python3 scripts/dv.py vplan sources`, `python3 scripts/dv.py vplan check` and `python3 scripts/dv.py vplan export`. Review the TOML diff with the workbook.
4. Run `python3 tests/sims/run.py --only gaps d0_gaps --out work/gaps` and `python3 docs/notes/m0-probes/run.py --out work/m0`. When an example that was refused runs now, try variants that have to fail before you change the expected result.
5. Run the formal checks, `python3 tools/local_ci.py --only formal`, before the commit. The tools that replay a counterexample read the messages of the simulator.
6. Run the regression, `python3 scripts/dv.py regress --tag functional --out work/full`, with `--evidence` and `--formal` as soon as items of the table rest on them. Compare its logs and its coverage with those of the last version, run by run. Run nothing else beside the formal checks.
7. Run `python3 tools/check_docs.py`. It lists the documents that were checked with another version. Change the line `Checked with` of a document only after its commands have run again.
8. Record what ran, and what could not run.

## Not confirmed

| What | How to check it |
| --- | --- |
| The whole functional regression with 0.7.5 on Linux x86-64 | `python3 scripts/dv.py regress --tag functional --out work/full` there |
| Whether a cast of a difference such as `longint'(value - low[31:0])` has to be computed with 32 or with 64 bits. 0.7.4 and 0.7.5 give -1 for 1 - 2, and so does Verilator 5.054. Nobody has compared this with the text of IEEE 1800-2023. The bench uses a variable of 32 bits instead | Read the clause on casts |
| The other documents that `check_docs.py` lists | As in step 7 |
