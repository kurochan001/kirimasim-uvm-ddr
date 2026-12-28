# Record of step D5: the bench of ddr_mc

[日本語](d5-bench.ja.md) · This English text is the main version; where the two differ, this text holds.

Checked with: kirimasim 0.7.4, UVM 2020.3.2.

The UVM bench of the whole block, as step D5 of the [plan](../ddr/PLAN.md#steps) asks. It has the agents, the C driver, the scoreboard, the models of [D4](d4-model.md) and the checker [ddr_rules](d4-rules.md). A session that has not read the RTL has written it from the specification. Nobody has reviewed it.

## How it works

| Part | What it does |
| --- | --- |
| [ddr_mc_driver.c](../../sw/ddr_mc_driver.c) | The C driver. It starts the DRAM as section 5.3 says, enables and disables the block, and sends refreshes of software. It needs three functions of its platform: read a register, write a register, wait |
| [ddr_mc_sw_pkg.sv](../../tb/sw/ddr_mc_sw_pkg.sv), [ddr_mc_dpi.c](../../tb/sw/ddr_mc_dpi.c) | The platform of the driver in the bench |
| [ddr_mc_probe.sv](../../tb/env/ddr_mc_probe.sv) | Takes all ports of the block together as one value for each cycle |
| [ddr_mc_scoreboard.svh](../../tb/env/ddr_mc_scoreboard.svh) | Compares every cycle with the specification |
| [ddr_mc_order.svh](../../tb/env/ddr_mc_order.svh) | The order of the requests of section 5.5, as far as the ports show it |
| [ddr_mc_refresh_time.svh](../../tb/env/ddr_mc_refresh_time.svh) | The 40 cycles that an urgent refresh has, and one that is due while no request waits |
| [ddr_mc_status.svh](../../tb/env/ddr_mc_status.svh) | The refresh debt, INT_STATUS, the error log and the counters, as ranges |
| [ddr_mc_perf_monitor.svh](../../tb/env/ddr_mc_perf_monitor.svh) | Measures what chapter 7 limits, and watches the conditions of section 7.1 |
| [ddr_mc_checks.sv](../../tb/env/ddr_mc_checks.sv) | Connects `ddr_rules` twice, at the PHY interface and at the pins, and compares CL and CWL with the mode registers |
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
- Ranges: where the text leaves some cycles open, as for STATUS.BUSY, the debt, INT_STATUS and the counters, the scoreboard keeps what must be true and what may be. A register that is read, and irq, make the range smaller. Since the answers to Q-27 and Q-28 the ranges have the exact cycles.
- Deadline: each burst ends within 20,000 cycles, also when others go on meanwhile.

It does not judge:

| What | Who does |
| --- | --- |
| Distances between commands and the slots with data | `ddr_rules` |
| CL and CWL of the registers against the mode registers | `ddr_mc_checks`, at each enable |
| The rules of AXI4 and APB | The assertions of the two interfaces |
| Whether a write really arrives in the DRAM | The model of the DRAM, through the next read of the line |
| A pass between a read and a write whose order the ports do not show | The property `ap_max_pass` of D2. The scoreboard counts a pass only where the order is certain, so its limit is a bit too generous there |

### The tests

Each item with the priority 1 has a test of its own in the [item table](../../vplan/ddr_mc_items.xlsx), and some have a second one. A test ends with an error when one of its goals did not happen: the goals are the column "To cover" of its item.

| File in `tb/tests/` | Tests | How they judge |
| --- | --- | --- |
| [ddr_mc_start_tests.svh](../../tb/tests/ddr_mc_start_tests.svh) | `t_start_1600`, `t_start_2400` | The checkers and the model watch the start, and the lines are read back |
| [ddr_mc_rule_tests.svh](../../tb/tests/ddr_mc_rule_tests.svh) | `t_reset_values`, `t_access`, `t_field_limits`, `t_refused_access`, `t_reset_state`, `t_irq`, `t_events`, `t_shapes`, `t_log`, `t_pins` | Against tables of their own, written from the chapters 3, 4 and 6 |
| [ddr_mc_register_tests.svh](../../tb/tests/ddr_mc_register_tests.svh) | `t_registers`, `t_software` | The scoreboard. `t_software` sends each code of SW_CMD at least 100 times, with both values of each bit |
| [ddr_mc_axi_tests.svh](../../tb/tests/ddr_mc_axi_tests.svh) | `t_write_read`, `t_lengths`, `t_lengths_between`, `t_strobes`, `t_map`, `t_read_after_write`, `t_passes` | Against a small memory of their own, which knows only the bursts and their answers. `t_map` also looks into the DRAM at the place that section 5.4 gives |
| [ddr_mc_refresh_tests.svh](../../tb/tests/ddr_mc_refresh_tests.svh) | `t_enable`, `t_enable_long`, `t_disable`, `t_refresh_load`, `t_refresh_load_2400`, `t_refresh_urgent`, `t_refresh_idle` | `ddr_rules` and the scoreboard, and counts of their own |
| [ddr_mc_limit_tests.svh](../../tb/tests/ddr_mc_limit_tests.svh) | `t_limits`, `t_bank_limits`, `t_rank_limits`, `t_refresh_limits`, `t_faw_over_enable`, `t_turn_over_enable` | `ddr_rules`, which also tells whether a limit was met exactly |
| [ddr_mc_goal_tests.svh](../../tb/tests/ddr_mc_goal_tests.svh) | `t_apb_rules`, `t_axi_rules`, `t_codes`, `t_data_slots`, `t_requests`, `t_banks`, `t_counters` | The assertions, `ddr_rules` and the scoreboard judge these items in every test. These tests are the random traffic of `t_random`, and show that the cases of one item have come |
| [ddr_mc_traffic_tests.svh](../../tb/tests/ddr_mc_traffic_tests.svh), [ddr_mc_refused_tests.svh](../../tb/tests/ddr_mc_refused_tests.svh) | `t_random`, `t_reset`, `t_refused` | The scoreboard |
| [ddr_mc_perf_tests.svh](../../tb/tests/ddr_mc_perf_tests.svh) | `t_read_latency`, `t_both_directions` | The performance monitor |

Not all that the items ask for is in a simulation of the whole block:

| Item | What is missing here | Where it is |
| --- | --- | --- |
| LIM-03 | A violation of one slot, in the test of the checker | `ddr_rules_limits` of [D4](d4-rules.md#tests) |
| REF-01, REF-07 | A debt of 8 with controlled answers, a delay beyond 8 intervals, both sides of the limits at the pins | `ddr_rules_deadlines` and `ddr_rules_refresh` of D4, and the self-test of the scoreboard. The planted bugs `refresh_short_counter` and `top_refresh_after_debt` show the first two with the block |
| LIM-05 | Each limit of the table exactly, in one run | One run of `t_limits` has to meet 12 of the 20 rules exactly. `t_bank_limits`, `t_rank_limits` and `t_refresh_limits` have to meet all of their rows. No test has met TRP before MRS or ZQCL exactly: software cannot come so close |

## Choices

- The C driver runs unchanged, through DPI-C. Its three functions call tasks that the SystemVerilog side exports. Such a task starts a transfer of the APB agent, or waits, and the C function goes on when the task returns. The other way was to let the driver write a list of steps that a sequence plays afterwards. The driver could then not react to what it reads, and would not be the code that runs on a chip.
- A test may shorten the two long waits of the start, 200 us and 500 us. The default of the bench is 1 us each, and -1 waits in full.
- The first `ddr_rules` stands at the PHY interface. Its limits and POSTPONE come from the registers as the accesses on APB have left them, and no signal comes from inside the block. A block that uses another value than the one it has accepted breaks a limit. The second one stands at the pins and has the limits of the device.
- STATUS.BUSY is not at the ports. The bench counts it there: a burst is outstanding or a request waits, in the words of the sections 1.4 and 2.3, or a command of software is under way. The rules of the refresh for a block without a request need this.
- Software completes the start of section 5.3 before the first enable after each reset of the DRAM (9.2#1), and without it nothing is specified (9#1). So every test starts the DRAM before it enables the block. The tests of the registers begin with the DRAM in reset and the block disabled. `t_software` keeps the DRAM in reset all the time, because it sends commands that no DRAM is ready for, and switches off the rule `CMD_CKE`. It never enables the block. Each run lists in the line `UNUSED` the rules at the PHY interface that had nothing to look at.
- `t_pins` sends all 12 changes of the two bits of PINS (SW-01). A DRAM forbids some of them, so the model is off the pins until they are over, and then the DRAM gets its power-up and the whole start. While it is off, and at no other time, three rules of `ddr_rules` are off at both places: RESET_LOW, CKE_WAIT and CKE_DROP. Their clauses in section 5.3 bind the software that starts a DRAM, and with none at the pins they bind nobody. No order of the changes avoids them, since CKE falls in one of them while RESET_n is 1. The test compares every switch of both checkers with its value of before, after the return and at its end.
- `t_requests` (ORD-01) has MAX_PASS at 0. With another value a changed order of two requests can be an allowed pass, and nothing outside tells it from an error.
- A test works towards its goals: it chooses the bank, the bit or the limits that are still missing, or goes on until all have come, with a bound. The goals do not depend on a lucky seed.
- Section 9.2 makes software send the REFRESH commands that a disable costs, with the interval that it cuts short. The tests keep an account of them, since the checker at the pins counts whoever sends them.
- With the limits of a real device not every row of section 5.7 decides. TRC is TRAS and TRP together at both speeds, so an error in it would not show. The tests of the limits therefore draw their limits at random in the ranges of section 4.3.
- Where the place of a read among the writes is open, a pass between them cannot be counted from outside. `t_passes` therefore makes a write wait whose answer has come, and sends the reads behind it (5.5#6).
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
| Coverage, which the runner measures. No goal is set for it before D6 | Lines 898 of 901, branches 565 of 568, toggles 15,867 of 16,772, covergroups 103 of 131, covers of the RTL 17 of 70 |

The summary of the tool calls the source changed. The only file outside the commit was the link to the directory with the UVM library.

After `cc43591` the model of the DRAM and both monitors in `tb/ddr/` have changed. The regression has not been repeated with them. On `5d09fef`, which has these changes, each of the 46 tests ran once with seed 1, without coverage: all pass, with every goal reached.

### More seeds

A goal has to be reached with every seed, not with a lucky one. On `967f13a` with the tests of `0f5ac79` each of the 46 tests ran with the seeds 1 to 5, and `t_pins`, `t_enable`, `t_rank_limits` and `t_apb_rules` with 1 to 8. 241 of these 242 runs passed, and all goals were reached. This has only shown goals that fail in more than about one seed of five.

The one failure was `t_registers` with seed 5. It enabled the block while the DRAM was in reset, and `ddr_rules` missed a REFRESH that stood at the PHY interface in time. Two things came out of it. The checker did not count the REFRESH commands during a reset, which its session has corrected (Q-40). And the test asked for something that nobody promises, since software starts the DRAM before the first enable (9.2#1, 9#1). `t_registers` and `t_field_limits` now do so. Both, `t_strobes` and `t_pins` passed with the seeds 1 to 5 on the same bench as that of `cc43591`.

Before that, four tests had missed a goal with one of their seeds: `t_enable` (2), `t_access` (2), `t_rank_limits` (3) and `t_apb_rules` (5). Each now works towards the goal. No goal was taken away.

### The self-tests

| What | Result |
| --- | --- |
| `python3 tests/sims/run.py --only ddr_scoreboard` | Pass. 162 parts: 132 plant a fault into a recorded run and want its report, 30 want none. The parts want 28 different names of reports |

Not run by this session: the check `sims` as a whole with the simulations of D2 and D4, the planted bugs of these steps with their own checks, `formal`, `unr`, `trials`, Linux and CI.

## Run times

The regression took 23 minutes with 4 jobs, while the load of the Mac was between 70 and 160, and 31 minutes of processor time.

| Tests | Processor time of one run with coverage, at most |
| --- | --- |
| `t_refresh_load_2400` | 74 s. Without coverage 60 s on average |
| `t_refresh_load` | 54 s. Without coverage 44 s |
| `t_random`, `t_codes`, `t_data_slots`, `t_counters` | 33 to 41 s. It depends on the seed, which chooses the refresh interval and the bursts |
| `t_disable`, `t_lengths_between`, `t_refresh_idle`, `t_faw_over_enable`, `t_irq`, `t_lengths`, `t_axi_rules`, `t_enable_long`, `t_refresh_urgent` | 26 to 31 s |
| The other 31 tests | 5 to 22 s |

The two tests of the load have the 12 intervals of the device that REF-07 asks for, and are not made shorter. They have the tag `functional` only, so no push runs them. The tag `smoke`, which CI runs with each push, has `t_reset_values`, `t_start_1600` and `t_write_read`, 5 to 6 s each. A cycle of the bench takes about 1.4 ms of processor time, with traffic or without.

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

All 23 were found on `cc43591`, with `python3 scripts/mutate.py --only <names>`.

| Bugs | What they break | Found by |
| --- | --- | --- |
| 19, `scb_*` | A limit of the scoreboard that is one cycle or one request too kind, or a fact that it forgets | The part of the self-test `ddr_scoreboard` that is aimed at it |
| `perf_latency_from_last` | The performance monitor counts one cycle too many | The same |
| `driver_cwl_high` | The C driver writes a CWL that is not that of the mode register | `LATENCY` in the test of INIT-01 |
| `top_cke_late`, `top_cke_twice` | CKE comes late, or changes twice | `t_pins` |

## A fault of the design that this bench found

`t_faw_over_enable` failed with its first run: with TFAW at 63, TRCD at 5 and TRRD_L at 5 to 7 the fifth ACTIVATE came 62 clocks after the first one, across a disable and a quick enable. Section 5.7 has no exception for a disable. Both `ddr_rules` reported it, and the test counts the same distance by itself. The session of D2 has [corrected it](d2-rtl.md#a-fault-that-the-bench-of-d5-found), and the old fault is the planted bug `limits_lost_at_rest`.

After the correction 8 seeds of `t_faw_over_enable` and 8 of `t_turn_over_enable` passed. With TFAW at 63 the least distance is 64 clocks. For the turns of the direction the least WRITE to READ is 60 clocks at a limit of 39, and the least READ to WRITE 63 at a limit of 31.

## Questions to the specification

The six questions of this session are Q-26 to Q-31 of the [questions](questions.md), and are answered. Q-38 came from the review of D4. The scoreboard keeps the answers.

## What this session has seen

The context of this session was replaced by a summary several times. The list below comes from the commands in its own transcript, which it has searched for the names of files.

Not opened: the RTL in `rtl/mc_*.sv` and `rtl/ddr_mc.sv`, the bench of D2 in `tests/sims/mc/`, the request of the review of D2, and `docs/notes/d0-trials/`. Of the review of D2 and of the table of its corrections in the record of D2 a search for the name `limits_window_hidden` showed one line each.

Shown without being asked for, from the original repository:

- `CLAUDE.md`, `AGENTS.md` and `HANDOFF.md` in several versions. `HANDOFF.md` sums up D2 and its reviews;
- the state of git, with the names of changed files, among them `rtl/ddr_mc.sv` and files of `tests/sims/mc/`, and the first lines of commits;
- in a listing of processes, the command lines of other sessions. Parts of the bench in `tests/sims/mc/` stood in them. They were not used.

Opened:

- the specification, the item table and the plan;
- `sims_ddr_mc.py`, which names the simulations of the RTL, to see how a bench is registered;
- the patches `bank_trc_lost`, `axi_long_read_short`, `axi_write_order` and `limits_window_hidden`, which show a few lines of the RTL each, after the tests had missed these bugs;
- of the record of D2 the section about the fault above, after its correction;
- the records of D3 and D4, the notes for D5 in the review of D3, and the review of D4;
- the agents, `ddr_rules` with its package and monitors, and the interfaces and packages of `tb/ddr/`, which the bench connects. Of the models of the PHY and the DRAM, what a test may ask or change, and their messages.

This session has also told the session of D2, in one message, how `ddr_rules` treats a command during a reset, with the names of three of its functions and of some of its signals. The rules keep these files from that session. Such points now go into a file that it passes on without reading.

A planted bug of the design also names in its first lines what it breaks. The session read these names and the messages of the assertions of the RTL when it looked for who had reported a bug.

## Not confirmed

| What | How to check it |
| --- | --- |
| The bench as a whole. Nobody has reviewed it | A review by another session |
| Goals that fail only rarely. Five seeds do not show them | The nightly regression of D6 with new seeds |
| The places of the planted bugs that this bench misses, or finds by chance: LIM-06, ACC-01 and EN-05 | Their tests in D6, and these bugs once more |
| The two long waits in full | One run of `t_start_1600` with `power_up_ns` at -1 |
| QDEPTH other than 8 | A second build with another QDEPTH |
| Saturation of the refresh debt with the block itself | A test with TREFI below TRFC / 4 + 40 that runs long enough. The self-test alone shows it |
| A counter that passes 2 to the power of 32 | A test that sets the counters from outside |
| The other four measures of section 7.2, coverage goals, long random runs | D6 |
| An internal error of kirimasim 0.7.4, also with 0.7.5 on macOS: `SIR verifier: foreign objects: empty or duplicate reflected name`. It stops the build and takes two things: an `import "DPI-C"` with `context` anywhere in the design, which nobody has to call, and a class with an unpacked array as `localparam` that one of its methods reads with a variable index | It is reported as [issue 460](https://github.com/kurochan001/kirimasim/issues/460). The session of D2 reduced it and tried 0.7.5. Linux is not tried. The bench uses an ordinary variable of the class. A `const static` array, or the array as a `localparam` of the package, builds too. Build the reduced file of the issue with the release that closes it |
| Linux, and a run in CI | Push, when the maintainer says so |
