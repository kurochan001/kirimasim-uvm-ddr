# Record of step D6: covergroups and assertions of the item table

[日本語](d6-coverage.ja.md) · This English text is the main version; where the two differ, this text holds.

Checked with: kirimasim 0.7.5, UVM 2020.3.2.

This part of D6 has the eleven items of the method covergroup with the priorities 2 and 3, and nine items of the method assertion (tasks T-21 and T-18 of the plan). Random traffic, the registers and the other items belong to other sessions. The bench is that of [D5](d5-bench.md).

## How it works

| Part | What it does |
| --- | --- |
| [ddr_mc_coverage.svh](../../tb/env/ddr_mc_coverage.svh) | The covergroups. It gets the record of all ports for each cycle, as the scoreboard does, and STATUS.REF_DEBT and STATUS.BUSY of the probe |
| [ddr_mc_distances.svh](../../tb/env/ddr_mc_distances.svh) | How far a command stands from the first command of each row of section 5.7, and which row alone held it back |
| [ddr_mc_port_rules.sv](../../tb/env/ddr_mc_port_rules.sv) | The assertions with their covers. All of it comes from the ports, but for STATUS.BUSY, STATUS.REF_DEBT and the four counters of commands |
| [ddr_mc_d6_coverage_tests.svh](../../tb/tests/ddr_mc_d6_coverage_tests.svh) | Directed tests for what the tests of D5 leave open |
| [ddr_mc_mode_sw.svh](../../tb/tests/ddr_mc_mode_sw.svh) | A platform of the C driver that starts the DRAM with other values in MR0 and MR2 |

All of them work in every test of the bench. A covergroup has the name of its item, such as `cg_acc_05`. The label of an assertion starts with `ap_`, and the covers beside it have the same name with `cp_`.

### What shows each item

The runner `evidence.py` judges the coverage of all runs of a regression. A covergroup passes when one build has hit every bin. An assertion passes when no run reported it and its covers have matched.

| Item | Covergroups, or assertion and covers | Test of its own |
| --- | --- | --- |
| ACC-05 | `cg_acc_05`, `cg_acc_05_unlisted` | - |
| EN-09 | `cg_en_09`, `cg_en_09_debt` | - |
| AXI-12 | `cg_axi_12`, `cg_axi_12_rows`, `cg_axi_12_strobes` | - |
| PHY-06 | `cg_phy_06` | `t_latencies` |
| MAP-03 | `cg_map_03`, `cg_map_03_bits` | - |
| ORD-07 | `cg_ord_07` | - |
| CMD-07 | `cg_cmd_07_count`, `cg_cmd_07_kind`, `cg_cmd_07_bank` | - |
| LIM-08 | `cg_lim_08` | `t_limit_phases_2400` |
| LIM-09 | `cg_lim_09` | `t_limit_phases` |
| REF-09 | `cg_ref_09`, `cg_ref_09_banks` | `t_refresh_states` |
| BAD-03 | `cg_bad_03`, `cg_bad_03_length` | - |
| RST-03 | `ap_reset_outputs`, with 13 covers `cp_reset_*` | `t_reset_outputs` |
| RST-04 | `ap_controls_known`, `cp_controls_known_x` | `t_unwritten_line` |
| EN-06 | `ap_busy_with_work`, `ap_busy_falls`, with 5 covers `cp_busy_*` | - |
| EN-07 | `ap_quiet`, `cp_quiet_until_reset` | `t_long_idle` |
| AXI-09 | `ap_eight_reads`, `ap_eight_writes`, `cp_eight_reads`, `cp_eight_writes` | - |
| CMD-03 | `ap_no_row_in_vain`, `cp_no_row_in_vain_shut` | - |
| LIM-04 | `ddr_rules` at the pins, which counts the limits that were met exactly | `t_pin_limits`, `t_pin_limits_2400` |
| REF-04 | `ap_urgent_first`, `cp_urgent_first_waits` | - |
| STAT-02 | `ap_count_near`, `ap_refreshes_apart`, with 4 covers `cp_count_*` | - |

`ddr_rules` is no assertion with a label, so `evidence.py` cannot name it. LIM-04 therefore has tests, and each of them ends with an error when a limit was not met exactly at the pins.

### The tests

| Test | What it does |
| --- | --- |
| `t_limit_phases`, `t_limit_phases_2400` | Change the limits until each row of section 5.7 was met exactly with each remainder by 4 and from each phase, by a command that no other row held back. Then each row is met at the limit, one above, two or three above, and further away |
| `t_pin_limits`, `t_pin_limits_2400` | Traffic with the limits of the device until each of them was met exactly at the pins |
| `t_latencies` | Starts the DRAM four times, with CL and CWL of 9 to 12, and sends traffic with odd limits. Then it starts it with CL 24 and CWL 16, and with CL 22 and CWL 18 |
| `t_refresh_states` | Reads, writes and both to one bank, with a POSTPONE of 6 and 7, until a refresh went at a debt of 7 and of 8. At the end the debt grows to 8 without traffic, because two intervals of the block end within one TRFC |
| `t_reset_outputs` | Resets the block while an output has another value than after a reset, until this was so for each of 13 outputs |
| `t_unwritten_line` | Reads eight lines that nobody has written, between other bursts |
| `t_long_idle` | Starts the DRAM, stays disabled for more than ten intervals, resets the DRAM and starts it again |

A test takes its goals from the counts of the covergroups, and works until they are met, with a bound.

## Choices

- ACC-05: an access counts when it has one reason alone. An offset without a register has no access type, so `cg_acc_05_unlisted` crosses it with the direction only.
- EN-09: the state in the cycle of the access that clears CTRL.ENABLE.
- AXI-12: only bursts that the block serves. For the rows, two bursts follow each other in the order of their addresses, and a read stands before a write of the same cycle.
- MAP-03: only the bits that the size of the memory has. The scoreboard judges that the others are 0 (`SCB_COMMAND`).
- ORD-07: requests stand in the order in which they begin to wait, and the nearest earlier one to the same line counts.
- CMD-07: the state of the bank when the request begins to wait.
- LIM-08: when several first commands hold a row, the one whose limit ends last counts, with the limit of the time of that command (5.7#23).
- LIM-09: a bin counts only when this row alone is right at its limit. Otherwise another row could hide an error of one slot.
- REF-09: the debt before the edge at which the unit leaves it, and the banks before the PRECHARGE commands for this refresh.
- BAD-03: a burst counts for its reason when it has one alone. "Address and another" is a bin of its own. Every other double reason counts for the length.
- A command counts only while RESET_n and CKE of the DRAM are 1. `t_software` sends codes of all kinds to a DRAM in reset, and they are no pairs of commands.
- No test writes a mode register after step 6 of the start (Q-23). For PRECHARGE to "MRS, ZQCL" the software sends ZQCL.
- STAT-02: the first version of `ap_refreshes_apart` asked for 16 cycles in every case, and failed in `t_software`. That test sends REFRESH codes without a wait to a DRAM in reset, which 5.2#5 allows. So the assertion was wrong, and not the design.
- STAT-02: the first version of `cp_count_refreshes` counted every distance from 16 cycles on. A trial with `ddr_mc_port_rules` alone sent two REFRESH commands. With 15 cycles between them the assertion fails, 16 hit the cover, and 17 and 64 do not. 16 cycles with CKE at 0 in between do not hit it either. The covers for READ, WRITE and ACTIVATE are hit by two cycles that follow each other, and not by two with a cycle between them.
- STAT-02: `t_count_wrap` (STAT-03) sets the counters to FFFF_FFFE, and `ap_count_near` took this jump for a wrong count. The bench now tells the rule the value, and the rule goes on from there. It uses the value that the bench gives, and not the one that the counter shows. It compares differences only, so the step from FFFF_FFFF to 0 is judged like every other one.
- STAT-02: `ap_refreshes_apart` also failed in `t_software_wait` (SW-04), which sends two REFRESH commands with WAIT 0 on purpose. Software alone keeps section 5.7 for its commands (5.2#5), and the block only for its own ones (5.7#1). So the test bends the rule, and the exception belongs to it. The table below has it.
- PHY-06: the data of a READ with CL 24 begins 6 cycles after the cycle of the command, and that of a WRITE with CWL 16 begins 4 cycles after it. No run of the regression had these two distances before.
- At the end of each test the covergroups are checked themselves. The number of exact distances of each row has to be that of `ddr_rules`, which finds them in another way (`DISTANCES`). And no burst and no request may be left open (`COVERAGE_OPEN`). The first comparison found an error of the new code: it counted a PRECHARGE of all banks when no bank was open, which counts as none (5.7#22).

### Three rules that a test needs to bend

| Test | What | Why | What still checks the rule there |
| --- | --- | --- | --- |
| `t_unwritten_line` | The assertions of `axi4_if` are off, and the monitor counts `AXI4_UNKNOWN` as information. This holds only in the cycles in which RVALID is 1 and RDATA has an X, 16 beats in a run | The agents take every X on RDATA for an error, and RST-04 asks for this X | `ap_controls_known` looks at all outputs that the item names, in every cycle. The scoreboard compares RID, RRESP and RLAST of each beat. The next cycle has all checks again |
| `t_refresh_states` | The DRAM has an interval of 160 cycles. In the last part the block has one of 70 | A debt of 8 without traffic needs a TRFC that is longer than an interval of the block. The first part has 160 for both | Nothing is off. `ddr_rules` judges the block by its own interval at the PHY interface, and by that of the DRAM at the pins. The DRAM gets a REFRESH every 142 cycles or more often |
| `t_software_wait` | While the test sends its two close REFRESH commands, `ap_refreshes_apart` asks for 2 cycles and not for 16. This holds only when both are commands of software. The test switches it on and off beside the same exception of `ddr_rules` | SW-04 asks for two REFRESH commands closer than TRFC | The 2 cycles of 5.2#3 and 5.2#4 are judged. A REFRESH of the block itself needs its 16 cycles also then |

An earlier version of `t_refresh_states` gave the checker at the pins an interval three times as long in all parts. The version of this table does not change the checker.

### Bins and covers that cannot be reached

No script leaves a bin out. The bins stand in covergroups of their own, with `_unreached` in the name, so they stay visible in the report and do not hide an open bin of the others. On 2026-12-29 the maintainer [accepted](d6.md#coverage-exclusions) that these 50 bins are no targets. The reasons need another look when the specification, the design or the sampling changes, or when one of the bins is hit.

| Item | Bins | Reason | What shows it |
| --- | --- | --- | --- |
| ACC-05 | 16: a read with the reason PSTRB, value below, value above or wrong time, for each of 4 access types | Only writes have these reasons | 4.1#11, 4.1#12. The scoreboard compares each PSLVERR with these clauses |
| ACC-05 | 6: a write to an RO, W1C or WO register with a value below or above the range | Section 4.3 has ranges for RW fields only | 4.3#4 to 4.3#32. The scoreboard, as above |
| ACC-05 | 2: a write to an RO or W1C register at the wrong time | Section 4.3 has a time for RW and WO fields only | The same |
| CMD-07 | 1: four commands in one cycle | The specification allows it (5.6#8). The design has one output each for a READ or WRITE, an ACTIVATE and a PRECHARGE, and a REFRESH or a command of software comes alone | The ports of [mc_sched.sv](../../rtl/mc_sched.sv), and its property `ap_refresh` |
| CMD-07 | 6: MRS and ZQCL in the phases 1 to 3 | Software sends its commands in phase 0 | 5.2#3. The rule `SW_PHASE` of `ddr_rules` in every test |
| LIM-09 | 15 of 16: PRECHARGE to MRS or ZQCL, but for the remainder 0 from phase 0 | Both commands are those of software and stand in phase 0. After a PRECHARGE of its own the block waits for TRP before software has the control | 5.2#3 and 5.1#8. The rules `SW_PHASE` and `HANDOVER` |
| REF-09 | 4: a debt of 0 with the end of an interval, for each kind of traffic | 5.8#2 lets a refresh retire a unit at the edge at which it comes due. The design begins only when the debt is not 0 | The formal property `ap_due` of [mc_refresh.sv](../../rtl/mc_refresh.sv) |

Two items asked for a case that is no bin and cannot come either. The maintainer has changed the text of STAT-02 since: it asks for READ, WRITE and ACTIVATE in two consecutive cycles each, and for two REFRESH commands exactly 16 cycles apart while the DRAM runs.

| Item | Case | Reason | What shows the case in its place |
| --- | --- | --- | --- |
| STAT-02 | REFRESH commands in cycles that follow each other | With a DRAM that runs, two of them are at least 16 cycles apart, because TRFC is 64 or more (4.3#23, 5.7#21). Software may send them faster (5.2#5), to a DRAM in reset or in the test of SW-04, but its next command stands at least 2 cycles after the last one (5.2#3, 5.2#4) | `ap_refreshes_apart` states both distances and holds in every test. `cp_count_refreshes` matches two REFRESH commands exactly 16 cycles apart, the nearest case with a DRAM that runs, and `ap_count_near` judges the counter there. That the counter would also count two in a row is the property `ap_refresh` of [mc_stats.sv](../../rtl/mc_stats.sv), which has no assumption about the distance |
| LIM-04 | TRP before MRS or ZQCL met exactly at the pins | The TRP of the device is 11 or 17, and two commands of software are a multiple of 4 apart | `ddr_rules_limits` of [D4](d4-rules.md#tests), as for LIM-05 in D5 |

## The correction of t_turn_over_enable

This test of D5 (LIM-02) wrote MR2 after the start, to get a CWL of 20. The answer to Q-23 rules that out: tests write no mode register after step 6. The DRAM now starts with this CWL. The C driver does all steps as before, and `ddr_mc_mode_sw` gives its MRS of MR2, and TIM0 to TIM3 and LAT, the values of the test. The rest of the test and its goals are the same.

| What | Before | After |
| --- | --- | --- |
| Seeds 1 to 5 | not run again | All pass, 7 to 9 s each |
| Least distance over an enable | WRITE to READ 60 clocks at a limit of 39, READ to WRITE 63 at a limit of 31 ([D5](d5-bench.md)) | The same with each seed |
| `top_twtr_short` | Found, by the assertion `ap_sums` of the RTL alone | The same |
| `limits_lost_at_rest` | Not found | Not found. `t_faw_over_enable` finds it, as before |

The two bugs ran with seed 1 against the old form and the new one.

## What was run

On a Mac with Apple silicon, together with other sessions. The times are processor time with coverage.

### What the tests of D5 leave open

The bins of the 107 runs of the item table of D5, out of the regression of the next section and so from one build. This was before the join with the tests of the other sessions. A script of the session added them by their names.

| Item | Open | Which |
| --- | --- | --- |
| PHY-06 | 17 of 42 | CL with the remainders 0 and 2, CWL with 2 and 3 |
| LIM-08 | 13 of 186 | At 2400 one above for ACTIVATE to REFRESH, two or three above for PRECHARGE to REFRESH, and both for REFRESH. Every distance of PRECHARGE to MRS or ZQCL at both speeds |
| LIM-09 | 16 of 298 | ACTIVATE to PRECHARGE and REFRESH to a command with the remainder 2, WRITE to READ of the other group with 1, three single bins, and PRECHARGE to MRS or ZQCL |
| REF-09 | 3 of 31 | A debt of 7 with reads and with writes, a debt of 8 with reads |

The other seven items of the method covergroup were full, but for the bins that cannot be reached. Some of their bins came in one or two runs only.

### Before the join

On 2026-12-29 the functional tests ran in one build, with the rows of the 20 items in a copy of the table: 122 of 123 runs passed. `t_software` failed, through the first version of `ap_refreshes_apart` (see the choices). All bins of the covergroups that the rows name were hit, and 18 of the 19 rows with `evidence.py` passed. The row of STAT-02 failed for the same reason. After that the assertion, its cover and the last part of `t_refresh_states` were corrected.

The tests passed with the seeds 1 to 5. A run took 28 to 48 s for the two tests of the phases, 15 to 22 s for `t_refresh_states`, and up to 11 s for the others.

### After the join

On 2027-01-02, with the corrections, on `main` at `6fb8604`. The machine was busy, so the times are about twice as long as before.

| Test | Seeds | Result | Processor time of a run |
| --- | --- | --- | --- |
| `t_limit_phases` | 1 to 3 | Pass | 62 to 69 s |
| `t_limit_phases_2400` | 1 to 3 | Pass | 64 to 67 s |
| `t_refresh_states` | 1 to 3 | Pass | 36 to 37 s |
| `t_software` | 1 to 3 | Pass | 21 to 22 s |
| `t_latencies` | 1 to 3 | Pass | 18 s |
| `t_reset_outputs` | 1 to 3 | Pass | 16 to 18 s |
| `t_turn_over_enable` | 1 to 3 | Pass | 17 to 18 s |
| `t_pin_limits_2400` | 1 to 3 | Pass | 9 to 13 s |
| `t_pin_limits` | 1 to 3 | Pass | 8 to 10 s |
| `t_long_idle` | 1 to 3 | Pass | 10 to 11 s |
| `t_unwritten_line` | 1 to 3 | Pass | 8 s |

Each run of `t_refresh_states` had 34 pairs of REFRESH commands exactly 16 cycles apart. The seeds 1 and 2 of these tests alone hit every bin of PHY-06, LIM-08 and LIM-09.

### With the tests of the registers

The regression on `295b5c8` was the first one with the tests of [the registers](d6-registers.md) and these assertions together. 166 of its 169 test jobs and 18 of the 19 rows with `evidence.py` passed. `t_count_wrap`, `t_software_wait`, `t_software_close` and the row of STAT-02 failed, for the two reasons that the choices name. After the corrections, on 2027-01-02:

| Test | Seeds | Result |
| --- | --- | --- |
| `t_count_wrap`, `t_software_wait`, `t_software`, `t_counters`, `t_count_and_clear`, `t_refresh_states` | 1 to 3 | Pass |
| `t_access_cycle`, `t_set_and_clear`, `t_reserved_bits`, `t_refused_settings`, `t_no_action`, `t_log_kept`, `t_log_same_cycle`, `t_idle_and_enable`, `t_late_address`, `t_end_of_work`, `t_slow_manager`, `t_reset_during`, `t_full_start_1600`, `t_full_start_2400`, `t_full_queue` | 2 | Pass |
| `t_latencies` with the two new starts | 1 to 3 | Pass, 17 to 23 s |

Two trials drove the assertions alone:

- `ap_count_near`, with a counter that is set to FFFF_FFFE, 7FFF_FFFE, 8000_0000, 0 or 1234_5678. One of the first four commands after that is not counted, or counted twice. Each of the 40 cases gives one error. So does a counter that does not take the value, and a jump that nobody tells the rule. A right counter passes up to 3 cycles after the command, and fails from 4 on.
- `ap_refreshes_apart`, with two REFRESH commands. With the exception, a distance of 1 cycle fails for software, and 2 and 15 pass. For the block 2 and 15 fail, and 16 passes. Without the exception 15 fails.

The new starts of `t_latencies` reach three toggles of [mc_dfi.sv](../../rtl/mc_dfi.sv) that no run of the regression had. The numbers are the rises with seed 1, and the falls are the same:

| Signal | Four starts | Six starts |
| --- | --- | --- |
| `wr_new[3]` | 0 | 94 |
| `rd_new[5]` | 0 | 53 |
| `rd_valid_q[5]` | 0 | 53 |

## Planted bugs

Each bug ran with all seeds of the simulation of its item (`scripts/mutate.py`), on a copy of the item table that has the tests of this record. All 22 are detected, and the expected message was among the reports of the run. `sched_column_not_last`, `sched_refresh_last_phase` and `top_postpone_six` are no faults of the design. They keep to the specification, and show that a test ends with an error when its goal does not happen.

| Bug | What it does | Item and test | Expected message |
| --- | --- | --- | --- |
| `dfi_command_after_reset` | A command goes to the PHY interface in spite of a reset at the same edge | RST-03, `t_reset_outputs` | `ap_reset_outputs` |
| `axi_rvalid_from_data` | RVALID depends on the read data, and becomes unknown with it | RST-04, `t_unwritten_line` | `ap_controls_known` |
| `top_refresh_at_rest` | A REFRESH goes out at each interval while the block is disabled and idle | EN-07, `t_long_idle` | `ap_quiet` |
| `phy_activate_early` | A bug in the model of the PHY: an ACTIVATE leaves one slot too early | LIM-04, `t_pin_limits` | `pins/TRP` |
| `cov_groups_swapped` | The coverage mixes up the pairs of ACTIVATE of one bank group and of two | LIM-04, `t_pin_limits` | `DISTANCES` |
| `cov_refused_waits` | The coverage takes the lines of a refused read for requests | BAD-01, `t_shapes` and `t_refused` | `COVERAGE_OPEN` |
| `sched_refresh_last_phase` | A REFRESH always stands in phase 3 | LIM-09, `t_limit_phases` | `GOAL_OPEN` |
| `sched_column_not_last` | No READ or WRITE stands in phase 3 | PHY-06, `t_latencies` | `GOAL_OPEN` |
| `top_postpone_six` | A POSTPONE of 7 works as 6 | REF-09, `t_refresh_states` | `GOAL_OPEN` |
| `sched_column_when_urgent` | READ and WRITE go on while a refresh is urgent | REF-09, `t_refresh_states` | `ap_urgent_first` |
| `limits_trfc_short` | The wait after a REFRESH is 8 clocks too short | REF-09, `t_refresh_states` | `ap_refreshes_apart` |
| `top_busy_lingers` | STATUS.BUSY stays for five more cycles | STAT-01, `t_counters` | `ap_busy_falls` |
| `top_busy_without_writes` | STATUS.BUSY falls while answered writes are not in the DRAM | STAT-01, `t_counters` | `ap_busy_with_work` |
| `top_reads_counted_late` | STAT_RD counts a READ five cycles late | STAT-01, `t_counters` | `ap_count_near` |
| `axi_ninth_read`, `axi_ninth_write` | The block takes a ninth burst | AXI-05, `t_axi_rules` | `ap_eight_reads`, `ap_eight_writes` |
| `sched_row_in_vain` | The scheduler closes the row of a request before its READ or WRITE | CMD-01, `t_banks` | `ap_no_row_in_vain` |
| `stats_wrap_lost` | STAT_REF loses one REFRESH at its largest number | STAT-03, `t_count_wrap` | `ap_count_near` |
| `stats_wrap_twice` | STAT_RD counts the READ twice that takes it to 0 | STAT-03, `t_count_wrap` | `ap_count_near` |
| `init_refresh_twice` | A REFRESH of software with WAIT 0 goes out in two cycles that follow each other | SW-04, `t_software_wait` | `ap_refreshes_apart` |
| `dfi_far_read_early` | The data of a READ that begins 6 cycles after the command is taken a cycle early | PHY-06, `t_latencies` | `SCB_DATA` |
| `dfi_far_write_early` | The data of a WRITE that begins 4 cycles after the command is sent a cycle early | PHY-06, `t_latencies` | `SCB_DATA` |

- EN-06, AXI-09, CMD-03, REF-04 and STAT-02 have a row with `evidence.py` alone, which needs a whole regression. So the bugs of their assertions name another item, whose simulation shows them. `scripts/mutate.py` now leaves the rows with `evidence.py` out, because they fail for the good design too.
- The first 17 ran again after the join, with the RTL and the bench of that state. The last five came with the corrections after the regression. `limits_trfc_short` and `top_reads_counted_late` ran once more with them, and are detected by the same messages.
- One more bug was tried and dropped. It took the last first command instead of the one whose limit ends last. `t_limit_phases` did not find it, because limits change only at rest, so both are the same command. `cov_groups_swapped` took its place.
- The covergroups themselves have no bug for each bin. `DISTANCES` checks the rows of LIM-08 and LIM-09, and `COVERAGE_OPEN` the requests behind EN-09, ORD-07, CMD-07 and REF-09.

## Not confirmed

| What | How to check it |
| --- | --- |
| Nobody has reviewed the covergroups, the assertions, the tests or this record | A review with the [checklists](../ai/REVIEW.md) by another session or a person |
| A whole regression with the corrections after `295b5c8`, above all `e_stat_02` | `python3 scripts/dv.py regress --tag functional --evidence` |
| Whether a device allows CL 24 with CWL 16, and CL 22 with CWL 18, at one speed. Section 4.3 allows the values. The test takes the limits of DDR4-1600, for which section 5.3 has CL 11 and CWL 9. The codes are those of the DRAM model. Its [review](d4-model.md#not-confirmed) compared them with a public copy of document [2], and this session has not read [2] | The speed bins of document [1], and the mode registers in [2] |
| Whether the case of LIM-04 that cannot come at the pins may stay without a hit. No decision on it is written down | The maintainer decides, as for the bins above |
| The tests with other seeds than 1 to 5, and on Linux | The nightly regression and CI |
| The formal checkers did not run for this record. The properties `ap_due` and `ap_refresh` that the tables name passed in D2 | `python3 tools/local_ci.py --only formal` |
| The planted bugs of the other steps and sessions did not run with the changed `tb/env/`, but for the two of `t_turn_over_enable` | `python3 tools/local_ci.py --only mutants` |
| That STAT_REF counts REFRESH commands right in cycles that follow each other rests on a property, not on a simulation | The target `mc_stats` of `dv.py formal` |
