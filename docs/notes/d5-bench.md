# Record of step D5: the bench of ddr_mc

[日本語](d5-bench.ja.md) · This English text is the main version; where the two differ, this text holds.

Checked with: kirimasim 0.7.4, UVM 2020.3.2.

The D5 bench connects the agents, the C driver, the scoreboard, the [D4 models](d4-model.md) and [ddr_rules](d4-rules.md) to test the whole block as the [plan](../ddr/PLAN.md#steps) requires. A session that had not seen the RTL wrote the first version from the specification. Under [Q-41](questions.md#how-the-work-goes-on), a separate Codex session took over the remaining [corrections](#after-the-review-of-codex). The session that wrote the [review](review-d5.md) independently checked the corrections from both authors.

## How it works

![The bench of D5. The agents and the C driver work on ddr_mc, the probe takes all its ports, and the scoreboard, ddr_mc_checks and ddr_mc_busy_count judge, and the performance monitor reports values](../diagrams/ddr_bench_parts.svg)

| Part | What it does |
| --- | --- |
| [ddr_mc_driver.c](../../sw/ddr_mc_driver.c) | The C driver. It starts the DRAM as section 5.3 says, enables and disables the block, and sends refreshes of software. It needs three functions of its platform: read a register, write a register, wait |
| [ddr_mc_sw_pkg.sv](../../tb/sw/ddr_mc_sw_pkg.sv), [ddr_mc_dpi.c](../../tb/sw/ddr_mc_dpi.c) | The platform of the driver in the bench |
| [ddr_mc_probe.sv](../../tb/env/ddr_mc_probe.sv) | Takes all ports of the block together as one value for each cycle |
| [ddr_mc_scoreboard.svh](../../tb/env/ddr_mc_scoreboard.svh) | Compares every cycle with the specification |
| [ddr_mc_order.svh](../../tb/env/ddr_mc_order.svh) | The order of the requests of section 5.5, as far as the ports show it, and the passes of section 5.6 |
| [ddr_mc_refresh_time.svh](../../tb/env/ddr_mc_refresh_time.svh) | The 40 cycles that an urgent refresh has, and one that is due while no request waits |
| [ddr_mc_status.svh](../../tb/env/ddr_mc_status.svh) | Tracks refresh debt, the possible values of INT_STATUS and the events behind them, the error log and the counters |
| [ddr_mc_perf_monitor.svh](../../tb/env/ddr_mc_perf_monitor.svh) | Measures what chapter 7 limits, and watches the conditions of section 7.1 |
| [ddr_mc_checks.sv](../../tb/env/ddr_mc_checks.sv) | Connects `ddr_rules` twice, at the PHY interface and at the pins, compares CL and CWL with the mode registers, and STAT_CYCLES with the bit BUSY that the block counts |
| [ddr_mc_env.svh](../../tb/env/ddr_mc_env.svh) | Joins the agents, the register model with its predictor, and the parts above |
| [tb_ddr_mc.sv](../../tb/top/tb_ddr_mc.sv) | The block, the agents, and the models of the PHY and the DRAM |
| [tb/tests/](../../tb/tests/ddr_mc_test_pkg.sv) | The tests, which [sim.toml](../../tb/sim.toml) lists |
| [tb_ddr_scoreboard.sv](../../tests/sims/bench/tb_ddr_scoreboard.sv), [driver_host.c](../../tests/sims/bench/driver_host.c) | The self-test of the scoreboard and the monitor, and the test of the driver on the host |

### What the scoreboard compares

It gets one record of all ports for each cycle and works on the cycle that is 4 cycles old, because the block may change some registers up to 3 cycles before the command that they count. A test therefore ends with some idle cycles.

- Data: the commands to one line show the order of its requests. With it, the value of each byte that a READ returns is known when the READ stands at the PHY interface. The scoreboard compares all 8 bytes of each beat, but for bytes that nobody has written.
- Order: an answered write stands before a read whose address comes later, and a finished read before a write whose address comes later. Everything else is open, and the scoreboard accepts both orders. It joins the facts of all lines.
- Commands: each request gets one READ or WRITE. ACTIVATE and PRECHARGE need a reason of section 5.6.
- Refresh: an urgent refresh, and one that is due while no request waits, has its REFRESH within 40 cycles. From the third cycle of an urgent refresh on there is no ACTIVATE, READ or WRITE. After a PRECHARGE for a REFRESH this REFRESH is the next command of the block, also across a disable (Q-38).
- Ranges: where the text leaves some cycles open, as for STATUS.BUSY, the debt, INT_STATUS and the counters, the scoreboard keeps what must be true and what may be. A register that is read, and irq, make the range smaller, also for the reads after it. Since the answers to Q-27 and Q-28 the ranges have the exact cycles.
- Deadline: each burst ends within 20,000 cycles, also when others go on meanwhile.

It does not judge:

| What | Who does |
| --- | --- |
| Distances between commands and the slots with data | `ddr_rules` |
| CL and CWL of the registers against the mode registers | `ddr_mc_checks`, at each enable |
| The rules of AXI4 and APB | The assertions of the two interfaces |
| Whether a write really arrives in the DRAM | The model of the DRAM, through the next read of the line |
| A pass between a read and a write whose order the ports do not show | The property `ap_max_pass` of D2. The scoreboard reports a pass too many only when no order of the requests keeps the limit |
| When STATUS.BUSY falls, more exactly than the 4 cycles of section 5.1 | `ddr_mc_checks`, for the counter alone: STAT_CYCLES counts the edges at which the block shows BUSY |

### The tests

Each item with the priority 1 has a test of its own in the [item table](../../vplan/ddr_mc_items.xlsx), and some have a second one. A test ends with an error when one of its goals did not happen: the goals are the column "To cover" of its item.

| File in `tb/tests/` | Tests | How they judge |
| --- | --- | --- |
| [ddr_mc_start_tests.svh](../../tb/tests/ddr_mc_start_tests.svh) | `t_start_1600`, `t_start_2400` | The checkers and the model watch the start, and the lines are read back |
| [ddr_mc_rule_tests.svh](../../tb/tests/ddr_mc_rule_tests.svh) | `t_reset_values`, `t_access`, `t_field_limits`, `t_refused_access`, `t_reset_state`, `t_irq`, `t_events`, `t_shapes`, `t_log`, `t_pins` | Against tables of their own, written from the chapters 3, 4 and 6 |
| [ddr_mc_register_tests.svh](../../tb/tests/ddr_mc_register_tests.svh) | `t_registers`, `t_software` | The scoreboard. `t_software` sends each code of SW_CMD at least 100 times, with both values of each bit |
| [ddr_mc_axi_tests.svh](../../tb/tests/ddr_mc_axi_tests.svh) | `t_write_read`, `t_lengths`, `t_lengths_between`, `t_strobes`, `t_map`, `t_read_after_write`, `t_passes` | Against a small memory of their own, which knows only the bursts and their answers. `t_map` also looks into the DRAM at the place that section 5.4 gives |
| [ddr_mc_refresh_tests.svh](../../tb/tests/ddr_mc_refresh_tests.svh) | `t_enable`, `t_enable_long`, `t_disable`, `t_refresh_load`, `t_refresh_load_2400`, `t_refresh_urgent`, `t_refresh_idle`, `t_hand_over`, `t_hand_over_2400` | `ddr_rules` and the scoreboard, and counts of their own |
| [ddr_mc_limit_tests.svh](../../tb/tests/ddr_mc_limit_tests.svh) | `t_limits`, `t_bank_limits`, `t_rank_limits`, `t_refresh_limits`, `t_faw_over_enable`, `t_turn_over_enable` | `ddr_rules`, which also tells whether a limit was met exactly |
| [ddr_mc_goal_tests.svh](../../tb/tests/ddr_mc_goal_tests.svh) | `t_apb_rules`, `t_axi_rules`, `t_codes`, `t_data_slots`, `t_requests`, `t_banks`, `t_counters` | The assertions, `ddr_rules` and the scoreboard judge these items in every test. These tests are the random traffic of `t_random`, and show that the cases of one item have come |
| [ddr_mc_traffic_tests.svh](../../tb/tests/ddr_mc_traffic_tests.svh), [ddr_mc_refused_tests.svh](../../tb/tests/ddr_mc_refused_tests.svh) | `t_random`, `t_reset`, `t_refused` | The scoreboard |
| [ddr_mc_perf_tests.svh](../../tb/tests/ddr_mc_perf_tests.svh) | `t_read_latency`, `t_both_directions` | The performance monitor |

Not all that the items ask for is in a simulation of the whole block:

| Item | What is missing here | Where it is |
| --- | --- | --- |
| LIM-03 | A violation of one slot, in the test of the checker | `ddr_rules_limits` of [D4](d4-rules.md#tests) |
| REF-01, REF-07 | A debt of 8 with controlled answers, a delay beyond 8 intervals, both sides of the limits at the pins | `ddr_rules_deadlines` and `ddr_rules_refresh` of D4, and the self-test of the scoreboard. The planted bugs `refresh_short_counter` and `top_refresh_after_debt` show the first two with the block |
| LIM-05 | Exact TRP before MRS or ZQCL at the device settings. Software issues commands in phase 0, so it cannot separate them by exactly 11 or 17 slots | [The aggregate check](#checking-the-exact-limits) takes TRP_MRS from `ddr_rules_limits` and the other 19 paths from the block at each speed |

### Checking the exact limits

Run these commands from the repository root with fresh output directories.

```sh
python3 scripts/dv.py regress --tag functional --jobs 4 --out work/review-d5-final
python3 tests/sims/run.py --out work/sims --only ddr_rules_limits
python3 tests/sims/bench/check_ddr_limits.py work/review-d5-final/sim work/sims
```

[check_ddr_limits.py](../../tests/sims/bench/check_ddr_limits.py) requires a passing first attempt from one build for each of 14 runs. These are seeds 1–5 of `t_limits` and 1–3 of each of `t_bank_limits`, `t_rank_limits` and `t_refresh_limits`. Each test must run at both speeds. The script compares the final `EXACT` counts with `RULES`, including commands during shutdown, and requires each of the 19 paths at both speeds. It counts TRC and TRC_REF separately. The respective minimums of 12, 6, 10 and 3 distinct paths met exactly in a single run still apply.

For TRP_MRS the [D4 test](../../tests/sims/ddr/tb_ddr_limits.sv) uses five cases in four phases at each speed. Each case needs silence at the limit and a report at both observation points one slot below it. The remaining distance bins of LIM-08 belong to D6.

## Choices

- The C driver runs unchanged, through DPI-C. Its three functions call tasks that the SystemVerilog side exports. Such a task starts a transfer of the APB agent, or waits, and the C function goes on when the task returns. The other way was to let the driver write a list of steps that a sequence plays afterwards. The driver could then not react to what it reads, and would not be the code that runs on a chip.
- A test may shorten the two long waits of the start, 200 us and 500 us. The default of the bench is 1 us each, and -1 waits in full.
- The first `ddr_rules` stands at the PHY interface. Its limits and POSTPONE come from the registers as the accesses on APB have left them, and no signal comes from inside the block. A block that uses another value than the one it has accepted breaks a limit. The second one stands at the pins and has the limits of the device.
- The bench looks inside the block in one place only: `ddr_mc_checks` compares STAT_CYCLES with the bit BUSY that the registers get. The ports leave its last cycles open.
- STATUS.BUSY is not at the ports. The scoreboard counts it there: a burst is outstanding or a request waits, in the words of the sections 1.4 and 2.3, or a command of software is under way. The rules of the refresh for a block without a request need this.
- After each reset, tests that enable the block start the DRAM first (5.3, 9#1, 9.2#1). `t_software` first uses the normal DDR4-1600 startup with both checkers active. Only after another reset does it hold the DRAM in reset and switch off `CMD_CKE` at both observation points for arbitrary SW_CMD patterns. It restores and checks both masks. `UNUSED` lists the PHY rules that saw no applicable case.
- `t_pins` sends all 12 changes of the two bits of PINS (SW-01). A DRAM forbids some of them, so the model is off the pins until they are over, and then the DRAM gets its power-up and the whole start. While it is off, and at no other time, three rules of `ddr_rules` are off at both places: RESET_LOW, CKE_WAIT and CKE_DROP. Their clauses in section 5.3 bind the software that starts a DRAM, and with none at the pins they bind nobody. No order of the changes avoids them, since CKE falls in one of them while RESET_n is 1. The test compares every switch of both checkers with its value of before, after the return and at its end.
- `t_requests` (ORD-01) has MAX_PASS at 0. With another value a changed order of two requests can be an allowed pass, and nothing outside tells it from an error.
- A test works towards its goals: it chooses the bank, the bit or the limits that are still missing, or goes on until all have come, with a bound. The goals do not depend on a lucky seed.
- Section 9.2 makes software send the REFRESH commands that a disable costs, with the interval that it cuts short. The tests keep an account in cycles: the time since the start, less one tREFI for each REFRESH at the PHY interface, whoever has sent it. Software sends one when the time without one would get too long before the first REFRESH that the enabled block may send, or, at random, when a whole interval is unpaid. It sends none when 14 have come in the last two intervals. [ddr_mc_driver.h](../../sw/ddr_mc_driver.h) says what a caller of the driver has to count.
- With the limits of a real device not every row of section 5.7 decides. TRC is TRAS and TRP together at both speeds, so an error in it would not show. The tests of the limits therefore draw their limits at random in the ranges of section 4.3.
- `t_passes` uses the order that the ports establish. It follows a read among reads, a write among writes, or an answered write followed by reads (5.5#6).
- The deadline of 20,000 cycles for a burst is a number of the bench. The specification has no such limit.
- A planted bug in the C driver names the item INIT-01. The message `LATENCY` of the bench finds it. The test of the driver on the host finds it too, but it is no simulation, and only a report of a simulation counts.

## What was run

On a Mac with Apple silicon, on 2026-12-28, with kirimasim 0.7.4 and UVM 2020.3.2. Other sessions used the machine at the same time.

### The first regression

`python3 scripts/dv.py regress --tag functional --jobs 4 --out <directory>` on the commit `cc43591`.

| What | Result |
| --- | --- |
| Simulations | 105 of 105 pass. No failure, no time-out, nothing repeated |
| Tests and items | 46 tests for 37 items. 75 of the 112 items have no test yet and are not run |
| Seeds | 1 to n for each test, where n is the number in the item table: 10 for `t_random`, 5 for `t_limits`, 4 for `t_disable`, 1 to 3 for the others. The regression drew no new seeds |
| Goals | 44 tests name 1 to 6 goals each, and every one was reached in every run. The two tests of the performance have limits in the place of goals |
| `ddr_rules` | No report at either place. Of the limits between commands only TRP before MRS or ZQCL was never met exactly |
| Performance | PERF-01: 14 cycles, the limit is 20. PERF-03: 957 cycles, the limit is 1280 |
| Coverage measured by the runner | Lines 898 of 901, branches 565 of 568, toggles 15,867 of 16,772, covergroups 103 of 131, covers of the RTL 17 of 70 |

The summary of the tool calls the source changed. The only file outside the commit was the link to the directory with the UVM library.

The DRAM model and both monitors in `tb/ddr/` changed after `cc43591`. The next check, on `5d09fef`, ran each of the 46 tests once with seed 1 and no coverage. All passed and reached their goals.

### More seeds

A goal has to be reached with every seed, not with a lucky one. On `967f13a` with the tests of `0f5ac79` each of the 46 tests ran with the seeds 1 to 5, and `t_pins`, `t_enable`, `t_rank_limits` and `t_apb_rules` with 1 to 8. 241 of these 242 runs passed, and all goals were reached. This has only shown goals that fail in more than about one seed of five.

The one failure was `t_registers` with seed 5. It enabled the block while the DRAM was in reset, and `ddr_rules` missed a REFRESH that stood at the PHY interface in time. Two things came out of it. The checker did not count the REFRESH commands during a reset, which its session has corrected (Q-40). And the test asked for something that nobody promises, since software starts the DRAM before the first enable (9.2#1, 9#1). `t_registers` and `t_field_limits` now do so. Both, `t_strobes` and `t_pins` passed with the seeds 1 to 5 on the same bench as that of `cc43591`.

Before that, four tests had missed a goal with one of their seeds: `t_enable` (2), `t_access` (2), `t_rank_limits` (3) and `t_apb_rules` (5). Each now works towards the goal. No goal was taken away.

### Self-tests after the corrections

The reviewer reran all three checks on `de4df7e`. In a copy of the same revision, the only changes were `power_up_ns = -1` and passive timing messages. With seed 1, `t_start_1600` passed with the full power-up waits. RESET_n rose at 200,098,125 ps, CKE rose at 700,128,125 ps, and the test finished at 703,270 ns.

| What | Result |
| --- | --- |
| `python3 tests/sims/run.py --out work/scoreboard --only ddr_scoreboard` | Pass. 205 parts and 223 checks. 148 parts expect reports with 28 different names in total, 57 expect none |
| `python3 tests/sims/run.py --out work/driver --only driver_c` | Pass. 285 checks on the host |
| `python3 tests/sims/run.py --out work/sims --only ddr_rules_limits` | Pass. 4,141 checks |

### Functional regression on `de4df7e`

On 2026-12-28 the reviewer ran the [functional regression and limit checks](#checking-the-exact-limits) on a clean checkout of `de4df7e`, using macOS, kirimasim 0.7.4 and UVM 2020.3.2. The first simulation started at 21:35:30 JST and the last ended at 21:45:12 JST. The 105 runs on `cc43591` above are separate.

| Check | Result on `de4df7e` |
| --- | --- |
| Simulations | All 107 passed on the first attempt. The tests and seeds matched the [item table](../../vplan/ddr_mc_items.xlsx) |
| Tests and items | The [48 tests](../../tb/sim.toml) covered 37 items, including all 33 of priority 1 and four of priority 2. The other 75 items were outside this run |
| Goals | 46 tests declared goals. Counting each goal once per run, all 299 were met. The two performance tests checked limits directly |
| `ddr_rules` | Zero reports at both the PHY interface and the pins in every run |
| Performance | PERF-01 took 14 cycles against a limit of 20. PERF-03 took 957 cycles against a limit of 1,280 |
| Coverage measured by the runner | Lines 898 of 901, branches 565 of 568, toggles 15,866 of 16,772, covergroups 103 of 131, RTL covers 17 of 70. D6 checks the coverage goals |

LIM-05 passed at both DDR4-1600 and DDR4-2400. All 19 integrated paths hit their limits exactly at each speed. The separate TRP_MRS check passed 20 pairs at each speed, each pair comprising one exact case and one a slot below the limit.

The reviewer changed one input at a time in copies of the results. The script rejected all six changes. The first four omitted a run, duplicated a seed, marked a run as failed or mixed two builds. The last two removed one exact TRP_MRS case or all integrated TRCD hits at DDR4-1600.

### Local checks on `de4df7e`

On 2026-12-28 the reviewer ran `python3 tools/local_ci.py` from 21:45:37 to 22:12:01 JST. It exited with code 0. Thirteen checks passed, including detection of all 202 planted bugs. The script reported `none` for `unr` and `init` because they had nothing to check. Neither counts as a pass.

Formal verification covered 11 targets. It found no violations of 109 assertions up to the checked depths and reached 43 cover properties. Of these 152 results, 71 were recorded with both `kirimasim-formal-native` and `kirimasim-formal`, and 81 with `kirimasim-formal` alone.

### CI on `bc769e4`

On 2026-12-29 [all four jobs](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52359724992) passed on ubuntu-24.04 and macos-26. After `de4df7e` only documents and limits of time in the scripts had changed. The planted bugs took 62 minutes on Ubuntu and 12 on macOS. Two runs before this one had stopped on Ubuntu at a limit of time: 300 s for an item in `scripts/mutate.py`, and 30 minutes for the whole check in `tools/local_ci.py`. They are 60 and 80 minutes now.

## Run times of the first regression

The regression took 23 minutes with 4 jobs, while the load of the Mac was between 70 and 160, and 31 minutes of processor time.

| Tests | Processor time of one run with coverage, at most |
| --- | --- |
| `t_refresh_load_2400` | 74 s. Without coverage 60 s on average |
| `t_refresh_load` | 54 s. Without coverage 44 s |
| `t_random`, `t_codes`, `t_data_slots`, `t_counters` | 33 to 41 s. It depends on the seed, which chooses the refresh interval and the bursts |
| `t_disable`, `t_lengths_between`, `t_refresh_idle`, `t_faw_over_enable`, `t_irq`, `t_lengths`, `t_axi_rules`, `t_enable_long`, `t_refresh_urgent` | 26 to 31 s |
| The other 31 tests | 5 to 22 s |

The load tests each span 12 device intervals. They now belong to REF-01 and have the `functional` tag only. The `smoke` tests on each push are `t_reset_values`, `t_start_1600` and `t_write_read`. Each took 5 to 6 s in the first regression. A cycle of the bench used about 1.4 ms of processor time with or without traffic.

## Planted bugs

### In the design

Each of the 37 planted bugs in `rtl/` ran against tests of this bench that are aimed at the place. They were made for the simulations of D2. The assertions of the RTL are on in the bench, and a report of one of them says nothing about the bench. So the reports are counted by who made them. The bench itself is `ddr_rules`, the scoreboard, the tests, the models, and the assertions of the AXI4 and APB interfaces.

| Found by | Bugs |
| --- | --- |
| The bench, and no assertion of the RTL, 11 | `axi_long_read_short`, `axi_response_before_data`, `axi_strobe_lost`, `axi_write_order`, `dfi_act_bit16`, `dfi_enable_after_reset`, `init_wait_short`, `sched_opens_before_refresh`, `top_open_write_waits`, `top_refresh_after_debt`, `top_write_error_lost` |
| The bench, and an assertion of the RTL too, 23 | `axi_wready_early`, `bank_trc_lost`, `bank_wait_hidden`, `errlog_clear_ignored`, `fifo_overwrite`, `limits_faw_phase`, `limits_lost_at_rest`, `map_bank_or`, `queue_read_passes_write`, `queue_slot_changed`, `queue_slot_port`, `refresh_debt_after_command`, `refresh_edge_lost`, `refresh_short_counter`, `refresh_wanted_early`, `regs_clear_wins`, `sched_column_lost`, `sched_one_pass_more`, `sched_pass_one_way`, `sched_refresh_late`, `sched_rest_short`, `stats_clear_partial`, `stats_reset_one` |
| Only an assertion of the RTL, 1 | `top_twtr_short`, in `t_turn_over_enable`. With a TWTR_L of 15 no READ came close enough behind a WRITE, also not in `t_rank_limits` with the seeds 1 to 3 |
| Nobody, 2 | `axi_turn_lost` and `limits_window_hidden` |

What the misses say:

- `axi_turn_lost` keeps bursts waiting for longer, and the specification has no limit for that. The deadline of the scoreboard, 20,000 cycles, was not reached. `ddr_mc_edges` of D2 finds it.
- `limits_window_hidden` needs a TFAW that software makes shorter between a disable and an enable. LIM-06 asks for such changes and belongs to D6. `mc_waits` and the property `ap_exact` of D2 find it.
- `top_twtr_short` needs a limit at the end of its range, which is also in LIM-06.
- `regs_clear_wins` was missed by `t_irq` and `t_events`, and `sched_rest_short` by `t_disable` with the seeds 1 to 4. `t_refused` and `t_random` find them, by the chance of their timing. The items ACC-01 and EN-05, which aim at these places, belong to D6.
- `axi_write_order` was missed by `t_random` and `t_read_after_write`, because a changed order can be an allowed pass. Only `t_requests`, with MAX_PASS at 0, finds it.
- `axi_strobe_lost` was found by `t_random` alone at first. `t_strobes`, the test of its item, now keeps each byte of a line alone and finds it.

The first run of all 37 had seed 1, with the tests of `0f5ac79` and the checker and the models of `257a45a`. `axi_strobe_lost`, `axi_turn_lost`, `limits_window_hidden`, `regs_clear_wins`, `sched_rest_short` and `top_twtr_short` ran once more on `cc43591`, with up to four seeds and more tests.

### In the bench

The first 23 patches were all detected on `cc43591` with `python3 scripts/mutate.py --only <names>`. The table below describes that run. The current D5 set has 35 patches. Of 27 with the `scb_` prefix, 26 use `ddr_scoreboard` and `scb_zqcl_short` uses SW-02. The other additions exercise BUSY, ERR_ADDR and the two refresh accounting errors.

| Bugs | What they break | Found by |
| --- | --- | --- |
| 19, `scb_*` | A limit of the scoreboard that is one cycle or one request too kind, or a fact that it forgets | The part of the self-test `ddr_scoreboard` that is aimed at it |
| `perf_latency_from_last` | The performance monitor counts one cycle too many | The same |
| `driver_cwl_high` | The C driver writes a CWL that is not that of the mode register | `LATENCY` in the test of INIT-01 |
| `top_cke_late`, `top_cke_twice` | CKE comes late, or changes twice | `t_pins` |

## A fault of the design that this bench found

`t_faw_over_enable` failed with its first run: with TFAW at 63, TRCD at 5 and TRRD_L at 5 to 7 the fifth ACTIVATE came 62 clocks after the first one, across a disable and a quick enable. Section 5.7 has no exception for a disable. Both `ddr_rules` reported it, and the test counts the same distance by itself. The session of D2 has [corrected it](d2-rtl.md#a-fault-that-the-bench-of-d5-found), and the old fault is the planted bug `limits_lost_at_rest`.

After the correction 8 seeds of `t_faw_over_enable` and 8 of `t_turn_over_enable` passed. With TFAW at 63 the least distance is 64 clocks. For the turns of the direction the least WRITE to READ is 60 clocks at a limit of 39, and the least READ to WRITE 63 at a limit of 31.

## After the review of Codex

The first [review](review-d5.md) of `ae622b5` on 2026-12-28 raised points 1–14 and two further cases for BAD-01 and INT-02. A second look found point 15. The independent review of `de4df7e` found points 1–15 and both additional cases resolved. It found no new RTL fault. The review grants no approval. D6 needs a separate go from the maintainer.

| # | Gap in the bench | What changed |
| --- | --- | --- |
| 1 | Section 5.10#6. The ports show the end of BUSY only within 4 cycles, and each burst of work added its cycles to the range of the scoreboard | The new module `ddr_mc_busy_count` compares STAT_CYCLES at every edge with the bit BUSY that the block gives to its registers. The clear and the reset come from the ports. The check of the scoreboard at the ports stays. The fault of the review is the planted bug `top_busy_counted_late` |
| 2 | Section 5.10#7 and #9. Each read had a range of its own | The scoreboard keeps what a counter has shown. A counter of commands goes back only at a clear, and what it has shown is gone after that. A read of STAT_CYCLES fixes the count, and only cycles that may be busy come on top. Both know the wrap at 2^32 |
| 3 | Section 5.9#1. With two possible bits the scoreboard did not keep that irq had shown one of them | It keeps the set of the bits. A read that shows them all as 0 is an error until software clears one of them |
| 4 | Section 5.5 and 5.6#7. The pass was counted before the command had added its fact to the order | The facts come first. The pass limit also constrains the order. Once N later requests have passed a waiting request, its latest possible position is known. The scoreboard reports `SCB_PASS` when no order can keep all facts. This also finds passes that only a later command settles |
| 5 | Section 3#4 and 5.2#3. The search ended at the reset, but the message about the missing command came all the same | A reset in one of the 4 cycles drops the command. After the 4 cycles it changes nothing |
| 6 | Section 5.8#10 and 9.2#4. The test paid a whole interval and more for each disable | The account in cycles of [the choices](#choices). `t_hand_over` and `t_hand_over_2400` have 8 and then 9 hand-overs in less than two intervals of 7.8 us, more than 9 intervals that software pays alone, 3 to 4 intervals without the block, and a disable with three refreshes put off. The data is read after the last enable of each part. `t_refresh_load` and `t_refresh_load_2400` stand in the row REF-01 now |
| 7 | LOG-01 could miss a one-cycle delay after a refused address (6.3#1) | `t_log` observes APB reads of ERR_INFO and ERR_ADDR in the cycle after the AR or AW handshake. It requires all eight combinations of register, direction and response (SLVERR or DECERR). It still checks the second error and clears |
| 8 | EN-03 sampled the load before the write of CTRL | `t_disable` counts accepted AR minus RLAST, AW minus B and AW minus WLAST through the edge accepting CTRL = 0. Each of 11 disables needs 8 outstanding reads, 8 outstanding writes and data still due. For at least two rounds the time from accepted enable to the first read showing BUSY low after disable must be less than one interval |
| 9 | REF-02 gave credit before the read arrived | `t_refresh_idle` counts debt at the last READ or WRITE. It requires at least five old units and checks their uninterrupted payment. For an interruption, AR must arrive during TRFC after the second REFRESH, followed by READ and renewed REFRESH. A held write needs five payments strictly between AW and the last W of its first line |
| 10 | SW-02 counted accepted codes alone | `t_software` checks the phase-0 decodes of MR0–MR6, ZQCL with A10 high, both PRE forms and REFRESH on the running device. Under reset it compares the received and decoded counts for each code, requires both values of each forwarded bit and checks that code 6 with A10 low decodes as NONE |
| 11 | AXI-02, AXI-03 and ORD-02 could miss lengths, byte strobes and partial writes | The AXI monitor supplies the completed transfers for [the three goals](#axi-transfers) |
| 12 | CMD-04 omitted the same-bank conflict and lost passes for pure reads | The scoreboard counts proven passes for the designated target. The AXI monitor checks one target and 40 stream bursts for each of 30 combinations of MAX_PASS (0, 1, 4, 16, 255), the three direction pairs and the bank relation (different row in the same bank or another bank) |
| 13 | REG-ACCESS, REG-LIMITS and LIM-05 allowed incomplete sets | [The register tests](#register-access-and-limits) require witnessed writes, clears and boundary cases. [The timing check](#checking-the-exact-limits) requires every path at both speeds |
| 14 | The two refresh items lacked their own runs | REF-01 includes the two 12-interval load tests and REF-07 includes both handover tests of point 6. Each pair uses both real speeds and the 7.8 us device interval |
| 15 | One AXI_ERR could return after being observed and cleared (4.1#5, #7 and 5.9#4, #7) | The scoreboard keeps possible INT_STATUS values together with which events have already set their bits. Both irq and APB reads narrow the set. A late set on the clear edge and a second event remain possible, but one event can set its bit only once |

### AXI transfers

- AXI-02 requires 1, 2, 3, 4, 16 and 256 beats in `t_lengths` and 15, 17, 128 and 255 in `t_lengths_between`. Each length needs all 16 start bytes in both directions, excluding the initial fill. Both directions must also reach the final byte of a page.
- AXI-03 requires writing each of the 16 bytes alone and preserving each alone, plus the unaligned F8/FF pair and masked writes in `t_strobes`. The scoreboard compares the mask at the PHY interface. The D4 PHY test checks the inverted mask at the pins on the [rising edge](../../tests/sims/ddr/tb_ddr_phy.sv#L274) and [falling edge](../../tests/sims/ddr/tb_ddr_phy.sv#L282).
- ORD-02 requires both full and partial overwrites at each measured B-to-AR delay of 0, 1, 2, 5 and 20 cycles in `t_read_after_write`. It checks that a later AR saw a write pending for its own line.
- BAD-01 now includes a one-beat write and read at size minus 1 in all three sizes. `t_shapes` flips the last byte using strobe 0x80 and reads back the word to check that the other seven bytes stayed intact.

### Register access and limits

- REG-ACCESS uses accepted APB writes of 0 and 1 for every writable bit in `t_access`, including CTRL, PINS, SW_CMD and STAT_CLEAR. The W1C check requires a read of 1, an accepted write of 1 and a read of 0 on the same bit. `t_events` and `t_irq` check all three INT_STATUS bits, and `t_log` checks VALID and OVERFLOW in ERR_INFO.
- REG-LIMITS covers 22 fields. `t_field_limits` checks both endpoints and each representable neighbour outside the range. It tries all 44 endpoints and 21 neighbours when disabled and idle, when enabled and while busy with a software command. It checks PSLVERR and reads back the new or preserved value. Each attempt uses a value different from the one already held.
- INT-02 distinguishes reaching a debt of 9 from staying there. With TREFI at 64 cycles and TRFC at 1023 slots, `t_events` and `t_irq` see debt 9 and REF_LATE, clear the bit and wait 65 cycles. They require debt 9 without a new REF_LATE across a further tick without REFRESH.

### What the changes detect

- In the first round of corrections for points 2–5, twelve parts of the self-test failed on the old scoreboard. They covered resets 2, 3 and 4 cycles after a write to SW_CMD, a counter that goes back, STAT_CYCLES that goes back or goes on after its last cycle, a count that a clear leaves, two reads of INT_STATUS as 0 while irq is 1, and three orders with a pass too many.
- For point 4 the self-test compares 4,000 random cases of up to four writes and four reads with a search through every order. In the 223-check run, 2,325 cases had an order within the limit and 1,675 had none.
- For point 6, the first attempt timed out before injecting a fault. In the rerun `scripts/mutate.py` detected both faults. Dropping a partial interval (`sw_interval_lost`) triggered `DEV_GAP`. Rounding up on every disable (`sw_interval_rounded`) triggered `DEV_WINDOW`. The three REF-07 runs on the unchanged design passed.
- The first `top_log_addr_late` patch failed to build. After moving its declaration before use, a one-cycle delay triggered `LOG_LATE` in `t_log`. Decoding code 6 with A10 low as ZQCL (`scb_zqcl_short`) triggered `SW_DECODE`.
- In separate copies with seed 1, waiting 560 cycles before disable and omitting the interrupting read each triggered `GOAL_OPEN`. So did limiting `t_lengths` to 256 beats at byte 0, replacing the single-byte and random strobes with FF, omitting partial overwrites, omitting the same-bank case or using only writes in `t_passes`.
- With seed 1, the full `t_passes` showed maxima of 0, 1, 4, 16 and 80 for the five settings. Reads following answered writes reached the last two maxima. Pure reads and pure writes each peaked at 15. The writes-only variant still fails the goals of 16 and more than 16.
- The reviewer also tried replacing 128 beats with 127, omitting the R_SCHED lower endpoint only when busy and replacing the write of 1 to STAT_CLEAR with 0. Each change failed its test.
- For points 3 and 15, the self-test detected both `scb_irq_forgotten` and `scb_irq_reused`. A refused AR in cycle 12 can raise irq in cycle 13. If software clears that bit at the end of cycle 13, that same event cannot raise it again in cycle 14. The self-test also accepts a first set delayed until cycle 14 and overlapping errors. The reviewer independently replayed 128 cases. All 25 legal cases passed and all 103 illegal cases were rejected.

### Earlier runs during the corrections

Before the last changes to the timing and handover tests, 95 of the 96 runs of the 48 tests with seeds 1 and 2 passed. With seed 1, `t_bank_limits` missed TRAS because other limits dominated it in all three sets. `05bc20f` makes TRC, TRAS and the short limits decisive in one set each. The refresh interval range changed from 600–1500 to 600–1000 cycles to include a REFRESH in each set. The [handoff](d5-handoff.md) records 19 passing runs on `ae85d7f`.

## Questions to the specification

The first author raised Q-26 to Q-31 in the [questions](questions.md). Q-38 came from the review of D4. The scoreboard follows the answers.

## What the first author saw

The context of this session was replaced by a summary several times. The list below comes from the commands in its own transcript, which it has searched for the names of files.

Until the first regression not opened: the RTL in `rtl/mc_*.sv` and `rtl/ddr_mc.sv`, the bench of D2 in `tests/sims/mc/`, the request of the review of D2, and `docs/notes/d0-trials/`. Of the review of D2 and of the table of its corrections in the record of D2 a search for the name `limits_window_hidden` showed one line each.

Shown without being asked for, from the original repository:

- `CLAUDE.md`, `AGENTS.md` and `HANDOFF.md` in several versions. `HANDOFF.md` sums up D2 and its reviews;
- the state of git, with the names of changed files, among them `rtl/ddr_mc.sv` and files of `tests/sims/mc/`, and the first lines of commits;
- in a listing of processes, the command lines of other sessions. Parts of the bench in `tests/sims/mc/` stood in them. They were not used.

Opened:

- the specification, the item table and the plan;
- `sims_ddr_mc.py`, which names the simulations of the RTL, to see how a bench is registered;
- after the review, for the planted bugs that it asks for: of `rtl/ddr_mc.sv` the lines 84 to 130 and 218 to 260, with the registers, the lines of BUSY, the error log and the counters;
- the review of Codex;
- the patches `bank_trc_lost`, `axi_long_read_short`, `axi_write_order` and `limits_window_hidden`, which show a few lines of the RTL each, after the tests had missed these bugs;
- of the record of D2 the section about the fault above, after its correction;
- the records of D3 and D4, the notes for D5 in the review of D3, and the review of D4;
- the agents, `ddr_rules` with its package and monitors, and the interfaces and packages of `tb/ddr/`, which the bench connects. Of the models of the PHY and the DRAM, what a test may ask or change, and their messages.

This session has also told the session of D2, in one message, how `ddr_rules` treats a command during a reset, with the names of three of its functions and of some of its signals. The rules keep these files from that session. Such points now go into a file that it passes on without reading.

A planted bug of the design also names in its first lines what it breaks. The session read these names and the messages of the assertions of the RTL when it looked for who had reported a bug.

## Not confirmed

| What | How to check it |
| --- | --- |
| Goals that fail only rarely. Five seeds do not show them | The nightly regression of D6 with new seeds |
| The places of the planted bugs that this bench misses, or finds by chance: LIM-06, ACC-01 and EN-05 | Their tests in D6, and these bugs once more |
| QDEPTH other than 8 | A second build with another QDEPTH |
| A counter that passes 2 to the power of 32 | A test that sets the counters from outside |
| The other four measures of section 7.2, coverage goals, long random runs | D6 |
| An internal error of kirimasim 0.7.4, also with 0.7.5 on macOS: `SIR verifier: foreign objects: empty or duplicate reflected name`. It stops the build and takes two things: an `import "DPI-C"` with `context` anywhere in the design, which nobody has to call, and a class with an unpacked array as `localparam` that one of its methods reads with a variable index | It is reported as [issue 460](https://github.com/kurochan001/kirimasim/issues/460). The session of D2 reduced it and tried 0.7.5. Linux is not tried. The bench uses an ordinary variable of the class. A `const static` array, or the array as a `localparam` of the package, builds too. Build the reduced file of the issue with the release that closes it |
