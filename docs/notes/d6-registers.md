# Record of step D6: registers, enable, start and parameters

[日本語](d6-registers.ja.md) · This English text is the main version; where the two differ, this text holds.

Checked with: kirimasim 0.7.5, UVM 2020.3.2.

This record covers the task T-19 of the [plan workbook](../../vplan/ddr_mc_plan.xlsx): 24 items of the priorities 2 and 3 for the registers, the interrupt, the error log, the counters, the enable, the reset, the commands of software, the start and the depth of the queue. One session wrote the tests on the [bench of D5](d5-bench.md). It has read the RTL, the models and the checkers, and it has changed none of them.

All 24 items have a test or a simulation, and each passes. The tests found no fault of the function of the block. One point about an error message is corrected, see [What the tests found](#what-the-tests-found).

## The tests

A test ends with an error when one of its goals did not happen. The goals are the column "To cover" of its item. Most tests step one event over another, one cycle further in each round. They measure the distance at the ports, correct it, and judge each round by the distance that it really had. So they need no lucky seed.

| Test | Items | What it does |
| --- | --- | --- |
| `t_access_cycle` | APB-02 | Writes take effect in the cycle after the access, reads show the cycle of the access, and a write whose last edge is a reset edge does nothing |
| `t_set_and_clear` | ACC-01 | Steps a write of 1 over the event that sets each bit of INT_STATUS. REF_LATE was missing until the [review of the coverage](d6-unreached.md#the-covers) on 2027-01-02 |
| `t_reserved_bits` | ACC-02 | Writes 1 to the reserved bits of every register |
| `t_refused_settings` | ACC-03 | Writes the settings while the block is enabled or busy, and one field with a wrong value beside right ones. Nothing changes |
| `t_no_action` | ACC-04 | Refused writes to SW_CMD, STAT_CLEAR, INT_STATUS and ERR_INFO have no action |
| `t_log_kept` | LOG-02, LOG-03 | More errors after the first one, and each clear of VALID and OVERFLOW alone |
| `t_log_same_cycle` | LOG-04, LOG-05 | A clear of VALID beside a new error, and errors of a read and a write in one cycle |
| `t_idle_and_enable` | INT-03, EN-02 | INT_STATUS.IDLE stays 0 while the block is enabled, and an enable changes no counter and no log |
| `t_count_and_clear` | STAT-04 | Steps a write to STAT_CLEAR over a command of each kind |
| `t_count_wrap` | STAT-03 | Sets the five counters to 0xFFFF_FFFE and takes each over the end |
| `t_late_address` | EN-04 | New bursts begin in each cycle from 3 before to 3 after the edge of a disable |
| `t_end_of_work` | EN-05 | A disable with a debt of 0, 1, 4 and 7, each with all banks open, with one and with none. Then one with TRC as the last limit, and one after a long rest |
| `t_slow_manager` | EN-08 | A disable while a burst of 256 beats is held back for more than 10 intervals, once a write and once a read |
| `t_reset_during` | RST-02 | A reset of one edge in each of eight states of the work. The test looks into the cycle of the reset edge to see that it was the right state |
| `t_software_wait` | SW-03, SW-04 | Commands of software with a WAIT of 0, 1, 2, 255, 256 and 4095. Then two REFRESH commands closer than TRFC |
| `t_full_start_1600`, `t_full_start_2400` | INIT-03 | The C driver with the full 200 us and 500 us |
| `t_full_queue` | PAR-01 | Fills every place of the queue, with the depth of the build |

Three items rest on something else than a test of `tb/sim.toml`:

| Item | Shown by | What it does |
| --- | --- | --- |
| INIT-04 | The simulation `driver_mistakes`, and `ddr_rules_start` of D4 | See [the drivers with a mistake](#the-drivers-with-a-mistake) |
| INIT-05 | The simulations `ddr_phy` and `ddr_phy_2400` of D4 | All 90 pairs of CL and CWL with 50 bursts each. They write the mode registers with codes of their own, compare the slots at the pins and the data, and ask for each CL, each CWL and each remainder by 4. Nothing was missing, so there is no new test |
| PAR-02 | The builds `ddr_mc_q0`, `ddr_mc_q3` and `ddr_mc_q17` | They have to stop in the elaboration with the message about QDEPTH |

The new runner [sims.py](../../regress/runners/sims.py) lets an item name simulations of `tests/sims`.

### The drivers with a mistake

`driver_mistakes` starts the DRAM in the whole bench. The C driver runs as it is, and its platform makes one mistake in each run. The run announces the reports that name this mistake, and any other report, or a missing one, is an error.

| Mistake | Reported by |
| --- | --- |
| MR5 left out, or MR1 and MR2 swapped | Both checkers and the model of the DRAM |
| ZQCL left out | The checker at the PHY interface, at the enable |
| ZQCL with A10 at 0 | Both checkers and the model of the DRAM |
| The CL of the other speed in MR0 | Both checkers, and the comparison with LAT |
| RESET_n, CKE, TXPR or TMOD one cycle too short | Both checkers |
| The enable one cycle before TZQINIT | The checker at the PHY interface |
| CKE falls between two MRS | Both checkers and the model of the DRAM |
| A command before CKE rises | Both checkers and the model of the DRAM |
| MR0, MR2 and MR6 written again, with the same value or with a wrong value first | Nobody, as it has to be. Four lines are read back |

The block sends commands in phase 0 only, at least 3 cycles apart, so a driver cannot make every mistake of the item. In `ddr_rules_start` a synthetic driver makes the others: a wait that is one clock too short, TMRD also after a repeated MRS, TDLLK alone, a command at the edge at which CKE rises, and CK that is not stable for long enough.

## Choices

| Choice | Reason |
| --- | --- |
| `t_end_of_work` lets the debt grow in two ways: requests to four rows of one bank, or, without open banks, a TRFC longer than the interval | The block refreshes as soon as no request waits, so other traffic pays the debt too early |
| The bench sets the counters with `force` between two edges. The properties of `mc_stats` rest for one edge, and the scoreboard and the check of STAT_CYCLES get the same number | A counter needs hours of simulation to come to its end |
| `t_software_wait` switches TRFC off in both checkers for two commands, and on again after them | SW-04 asks for commands that break the limit |
| `t_full_queue` compares with the depth of the build, and not with the one in the design | A queue that is built too short would agree with itself |
| `refusal()` in [sim.py](../../scripts/sim.py) shows all errors of a build that has to fail | With QDEPTH 0 the message of the block is the last of 40, and kirimasim shows 20 |

## What was run

All runs were on macOS (Apple silicon), with at most 4 at a time.

| What | Result |
| --- | --- |
| Each test above with the seeds 1 to 5 | All 90 runs pass |
| `t_write_read`, the three tests of REF-01 and `t_full_queue` on the builds with QDEPTH 4 and 16 | Seed 1, all 10 runs pass |
| The three builds with QDEPTH 0, 3 and 17 | Each stops with the message |
| `driver_mistakes`, `ddr_scoreboard`, `ddr_phy`, `ddr_phy_2400`, `ddr_rules_start` | All pass |
| Tests of D5 after the changes of the scoreboard, the base test and the top: `t_random`, `t_reset`, `t_disable`, `t_software` and `t_counters` with the seeds 1 and 2, `t_start_1600` and `t_start_2400` with the seed 1 | All 12 runs pass |
| Unit tests of the scripts | 397 tests. One of them fails, for 25 patches whose item names no test yet, see [Not confirmed](#not-confirmed). All others pass |

Processor time of one run, in seconds, over the seeds 1 to 5:

| Test | Least | Most |
| --- | --- | --- |
| `t_access_cycle` | 7.6 | 8.8 |
| `t_set_and_clear` | 3.6 | 4.1 |
| `t_reserved_bits` | 2.9 | 3.4 |
| `t_refused_settings` | 3.2 | 4.2 |
| `t_no_action` | 3.9 | 4.5 |
| `t_log_kept` | 3.9 | 4.3 |
| `t_log_same_cycle` | 3.0 | 3.8 |
| `t_idle_and_enable` | 4.8 | 5.7 |
| `t_count_and_clear` | 9.3 | 10.5 |
| `t_late_address` | 3.6 | 3.7 |
| `t_end_of_work` | 25.9 | 31.2 |
| `t_slow_manager` | 9.5 | 10.2 |
| `t_software_wait` | 10.2 | 11.9 |
| `t_reset_during` | 15.8 | 18.7 |
| `t_count_wrap` | 4.5 | 4.7 |
| `t_full_queue` | 5.8 | 7.0 |
| `t_full_start_1600` | 82.3 | 84.5 |
| `t_full_start_2400` | 98.5 | 120.1 |

`driver_mistakes` takes about 50 s for its 14 runs. The two full starts are longer than 60 s, so they are for the functional regression only.

## Planted bugs

Each new check has a planted bug that it finds. The table names the IDs of the tests themselves. The scoreboard, the checkers or a property reported most of these bugs too.

| Patch | Item | Found by | Seeds | ID |
| --- | --- | --- | --- | --- |
| `regs_clear_wins` | ACC-01 | `t_set_and_clear` | 1 to 5, all | REG_VALUE |
| `regs_idle_clear_wins` | ACC-01 | `t_set_and_clear` | 1 to 5, all | REG_VALUE |
| `regs_late_clear_wins`, since 2027-01-02 | ACC-01 | `t_set_and_clear` | 1 | REG_VALUE |
| `regs_write_beats_reset` | APB-02 | `t_access_cycle` | 1, 2 | REG_VALUE |
| `regs_debt_late` | APB-02 | `t_access_cycle` | 1, 2 | DEBT_CYCLE |
| `regs_reserved_refused` | ACC-02 | `t_reserved_bits` | 1, 2 | REG_REFUSED |
| `regs_busy_of_setup` | ACC-03 | `t_refused_settings` | 1, 2 | REG_REFUSED |
| `regs_refused_changes_trcd` | ACC-03 | `t_refused_settings` | 1, 2 | REG_VALUE |
| `regs_refused_clears_counters` | ACC-04 | `t_no_action` | 1, 2 | REG_VALUE |
| `regs_refused_sends_command` | ACC-04 | `t_no_action` | 1, 2 | ACTION |
| `errlog_overflow_once` | LOG-02 | `t_log_kept` | 1, 2 | REG_VALUE |
| `regs_valid_clears_overflow` | LOG-03 | `t_log_kept` | 1, 2 | REG_VALUE |
| `errlog_clear_ignored` | LOG-04 | `t_log_same_cycle` | 1, 2 | REG_VALUE |
| `errlog_write_first` | LOG-05 | `t_log_same_cycle` | 1, 2 | REG_VALUE |
| `top_idle_while_enabled` | INT-03 | `t_idle_and_enable` | 1, 2 | IDLE_ENABLED |
| `top_enable_clears_counters` | EN-02 | `t_idle_and_enable` | 1, 2 | REG_VALUE |
| `stats_count_beats_clear` | STAT-04 | `t_count_and_clear` | 1, 2 | COUNT_CLEAR |
| `stats_clear_partial` | STAT-04 | `t_count_and_clear` | 1, 2 | COUNT_CLEAR |
| `stats_busy_saturates`, `stats_act_saturates` | STAT-03 | `t_count_wrap` | 1 to 3, all | COUNT_WRAP |
| `axi_address_late` | EN-04 | `t_late_address` | 1 to 5, all | LATE_ADDRESS |
| `sched_rest_short` | EN-05 | `t_end_of_work` | 1 to 5, all | END_EARLY |
| `sched_rest_no_trc` | EN-05 | `t_end_of_work` | 1 to 5, all | END_EARLY |
| `refresh_end_unpaid` | EN-05 | `t_end_of_work` | 1 to 5, all | END_DEBT |
| `refresh_stops_at_disable` | EN-08 | `t_slow_manager` | 1 to 3, all | END_DEBT |
| `axi_response_after_reset` | RST-02 | `t_reset_during` | 1 to 3, all | AFTER_RESET |
| `dfi_enable_after_reset` | RST-02 | `t_reset_during` | 1 to 3, all | AFTER_RESET |
| `init_busy_over_reset` | RST-02 | `t_reset_during` | 1 to 3, all | REG_VALUE |
| `init_wait_short` | SW-03 | `t_software_wait` | 1, 2 | SW_BUSY, SW_DISTANCE |
| `init_refresh_once` | SW-04 | `t_software_wait` | 1, 2 | SW_SENT |
| `top_depth_cut` | PAR-01 | `t_full_queue` with QDEPTH 16 | 1 | GOAL_OPEN |
| `driver_cke_short` | INIT-03 | `t_full_start_1600` | 1 | START_TIME |
| `checks_cl_unseen`, `checks_tmod_short` | INIT-04 | `driver_mistakes` | It has one seed | A report is missing |

- D5 found `regs_clear_wins` and `sched_rest_short` by chance only. The tests of ACC-01 and EN-05 find them with every seed tried.
- `regs_clear_wins`, `errlog_clear_ignored`, `stats_clear_partial`, `sched_rest_short`, `init_wait_short` and `dfi_enable_after_reset` are older patches. Their heads name a simulation of the RTL, and that stays as it is.
- No patch can stand for PAR-02, because an error of a build never counts as a report. By hand, without the check of the block and with wrong limits in it, the runner reports the builds.

The table has 33 patches, 27 of them new. The column "Seeds" says which seeds were tried while the tests were written. Every seed tried found the bug. On `c807c84`, `scripts/mutate.py --tests <test> --only <patch>` detected the 29 patches above `top_depth_cut` once more, with the seed 1. The bugs `top_depth_cut` and `driver_cke_short` were run by hand in a copy, and `scripts/mutate.py --only checks_cl_unseen checks_tmod_short` detected the last two.

## What the tests found

- No fault of the function of the block, of the models or of the checkers.
- With QDEPTH 0 the elaboration stops, as section 8 asks. But the message that names QDEPTH comes last, after 39 errors about widths, and kirimasim shows 20 errors by default. With 3 and 17 it is the only error. The session of D2 has corrected this: the message now stands alone for 0 too.
- The block takes no address in the first cycle after the edge of a disable. Section 5.1 allows it to, so the part of EN-04 "if the block allows one" cannot happen here. `t_late_address` reports the number, which is 0.
- There is no question to the specification.

## Not confirmed

| What | How to check it |
| --- | --- |
| The new tests on Linux | CI, once the item table names them |
| The tests of ORD-05 with QDEPTH 4 and 16. Another session of D6 writes them. `t_full_queue` stands in for them here | Add them to the two test rows of PAR-01, and run these |
| The new planted bugs by way of the item table. Before the table had the names, they were tried with the tests named directly | The check `mutants`. The table has the names now, so it runs the item of each patch |
| Goals that fail only rarely. Five seeds do not show them | The nightly regression with new seeds |
| The measurements of `t_full_start_2400` with a start that is too short. `driver_mistakes` runs at DDR4-1600 only | A run of `t_driver_mistake` with the other speed |
| The other tests of D5 after the changes of the scoreboard, the base test and the top | The functional regression |
| The new tests with code coverage switched on | The regression with coverage |
