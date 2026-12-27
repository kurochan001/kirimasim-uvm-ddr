# D5: the bench of ddr_mc

[日本語](d5-bench.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-28 · Phase 1. The driver, the scoreboard and the first tests are written from the specification by a session that has not read the RTL or the simulations of D2, nor `ddr_rules`. Nobody has reviewed them.

Checked with: kirimasim 0.7.4 and UVM 2020.3.2.

## The parts

| File | What it does |
| --- | --- |
| [ddr_mc_driver.c](../../sw/ddr_mc_driver.c) | The C driver. It starts the DRAM as section 5.3 says, enables and disables the block, and sends refreshes of software. It needs three functions of its platform: read a register, write a register, wait |
| [ddr_mc_sw_pkg.sv](../../tb/sw/ddr_mc_sw_pkg.sv), [ddr_mc_dpi.c](../../tb/sw/ddr_mc_dpi.c) | The platform of the driver in the bench |
| [ddr_mc_probe.sv](../../tb/env/ddr_mc_probe.sv) | Takes all ports of the block together as one value for each cycle |
| [ddr_mc_scoreboard.svh](../../tb/env/ddr_mc_scoreboard.svh) | Compares every cycle with the specification |
| [ddr_mc_order.svh](../../tb/env/ddr_mc_order.svh) | The order of the requests of section 5.5, as far as the ports show it |
| [ddr_mc_status.svh](../../tb/env/ddr_mc_status.svh) | The refresh debt, INT_STATUS, the error log and the counters, as ranges |
| [ddr_mc_perf_monitor.svh](../../tb/env/ddr_mc_perf_monitor.svh) | Measures what chapter 7 limits, and watches the conditions of section 7.1 |
| [ddr_mc_env.svh](../../tb/env/ddr_mc_env.svh) | Joins the agents, the register model with its predictor, and the parts above |
| [tb_ddr_mc.sv](../../tb/top/tb_ddr_mc.sv) | The block, the agents, and the models of the PHY and the DRAM of [D4](d4-model.md) |
| [tb/tests/](../../tb/tests/ddr_mc_test_pkg.sv) | The first tests, which [sim.toml](../../tb/sim.toml) lists |
| [tb_ddr_scoreboard.sv](../../tests/sims/bench/tb_ddr_scoreboard.sv), [driver_host.c](../../tests/sims/bench/driver_host.c) | The self-test of the scoreboard and the monitor, and the test of the driver on the host |

## How the C driver runs in the bench

The driver runs unchanged, through DPI-C. Its three functions call tasks that the SystemVerilog side exports. Such a task starts a transfer of the APB agent, or waits for cycles, and the C function goes on when the task returns. The rest of the bench runs meanwhile. A trial with kirimasim 0.7.4 showed that this works, also with a call through the handle of a class.

The other way was to let the driver write a list of steps that a sequence plays afterwards. It needs no tasks that take time, but the driver could not react to what it reads, and would not be the code that runs on a chip.

A test may shorten the two long waits of the start, 200 us and 500 us. The default of the bench is 1 us each, and -1 waits in full.

## What the scoreboard compares

It gets one record of all ports for each cycle and works on the cycle that is 4 cycles old, because the block may change some registers up to 3 cycles before the command that they count. A test therefore ends with some idle cycles.

- Data: the commands to one line show the order of its requests. With it, the value of each byte that a READ returns is known when the READ stands at the PHY interface. The scoreboard compares all 8 bytes of each beat, but for bytes that nobody has written.
- Order: an answered write stands before a read whose address comes later, and a finished read before a write whose address comes later. Everything else is open, and the scoreboard accepts both orders. It joins the facts of all lines.
- Commands: each request gets one READ or WRITE. ACTIVATE and PRECHARGE need a reason of section 5.6.
- Ranges: where the text leaves some cycles open, as for STATUS.BUSY, the debt, INT_STATUS and the counters, the scoreboard keeps what must be true and what may be. A register that is read, and irq, make the range smaller.

It does not judge:

| What | Who does |
| --- | --- |
| Distances between commands and the slots with data | `ddr_rules` |
| Urgent refreshes and the 40 cycles of section 5.8 | Nothing yet. The environment has to take this over in phase 2 |
| CL and CWL of the registers against the mode registers | Wrong data shows it. A check of its own comes in phase 2 |
| The rules of AXI4 and APB | The assertions of the two interfaces |
| Whether a write really arrives in the DRAM | The model of the DRAM, through the next read of the line |
| A pass between a read and a write whose order the ports do not show | The property `ap_max_pass` of D2. The scoreboard counts a pass only where the order is certain, so its limit is a bit too generous there |

## What was run

On macOS arm64, on a machine with much other work, so the CPU time counts and not the elapsed time.

| Run | Content | Result |
| --- | --- | --- |
| `driver_c` | The driver on the host, both speeds, refused accesses, a block that never becomes idle | Pass, 285 checks |
| `ddr_scoreboard` | 137 parts: 118 with one fault, 19 without a fault or with a legal variant | Pass: each part reports the announced IDs alone. Each of the 63 messages came at least once |
| `t_start_1600`, `t_start_2400` | INIT-01, and the same at the other speed: start, 20 lines written and read back | Pass |
| `t_registers` | 800 random accesses, half of them after the block is enabled | Pass |
| `t_software` | 60 writes to SW_CMD with random fields, a few of them with waits of 256 to 1200 cycles. The DRAM is in reset | Pass, 2 seeds |
| `t_refused` | 500 refused bursts, while software clears the log and INT_STATUS as often as the bus allows | Pass, 3 seeds |
| `t_random` | 600 random bursts in three parts, each with another map: speed, size, MAX_PASS, POSTPONE, TREFI and the stalls change with the seed, 12 % of the bursts are refused, and software reads, clears, disables and enables meanwhile | Pass, 7 seeds. The first version, with one map for each seed, passed 21 seeds with 12,938 bursts, 44,305 READ and WRITE commands and 224 REFRESH commands |
| `t_reset` | Three resets of one edge in the middle of random traffic, each with a new start after it | Pass, 1 seed. The first version passed 3 seeds |
| `t_read_latency` | First row of section 7.2 | 14 cycles, the limit is 20 |
| `t_both_directions` | Fourth row of section 7.2 | 957 cycles, the limit is 1280 |

A run of `t_random` in its first version took about 10 s of CPU time, or 16 ms for each burst (risk R-05). In idle cycles most of the time goes to the block and the two models, and the scoreboard with its sampler takes about a tenth.

## Planted bugs

In the bench: 12 patches weaken the scoreboard or the monitor, one at a time, and `ddr_scoreboard` finds all 12. Eleven faults in the C driver were tried once by hand, and `driver_c` found all 11. They are not in `mutants/`.

In the block: the first tests found 19 of the 24 patches of D2. For 11 of the 19 the first report came from an assertion inside the RTL, so nothing is said about the scoreboard alone there. For three of the 19, `sched_column_lost`, `sched_one_pass_more` and `stats_clear_partial`, the script was stopped before its summary, and the logs of the failed tests were read by hand. The tests missed these five:

| Patch | Why |
| --- | --- |
| `bank_trc_lost` | The distance of two commands. It needs `ddr_rules` |
| `top_open_write_waits` | The 40 cycles of section 5.8, which nothing in this bench checks yet |
| `refresh_short_counter` | It needs TREFI above 4095. `t_random` has at most 1200 |
| `refresh_edge_lost` | An interval has to end on the edge of a REFRESH, and software has to read the debt after it |
| `axi_long_read_short` | It needs a read of exactly 256 beats, which is a matter for AXI-02 |

The scoreboard found nothing in the block that contradicts the specification.

## Questions to the specification

| Clause | Question | Reading of the scoreboard |
| --- | --- | --- |
| 1.4#12, 5.1#9 | A request waits from the cycle in which the block takes the address. Then STATUS.BUSY would be 1 in this same cycle already, which no register can show. Does the time also include the cycle of the READ or WRITE? | Both are accepted: BUSY must be 1 from the cycle after the handshake on, and may be 0 or 1 in the cycle of the command |
| 5.8#2 | "In its issue cycle or up to 3 cycles earlier": is this the cycle whose last edge changes the debt, or the first one that shows the new value? | The first cycle that shows the new value is one of c - 3 to c + 1, with the command in the cycle c |
| 5.10#7 | The same for the counters, "at most 3 cycles before or after" | The new value is visible for the first time in one of c - 3 to c + 4 |
| 5.9#7 | From which edge do the 2 cycles of REF_LATE and IDLE count, when the debt or BUSY changes at an edge itself? | From the first cycle that shows the debt of 9, or BUSY at 0. The bit is 1 at the latest 2 cycles after it |
| 5.2#3 | With WAIT at 0, may the command of a second write stand in one of the 4 cycles after the first one? "The other slots of these cycles have no command" says no | Yes, since 5.2#4 allows the next command after WAIT + 1 cycles |
| 5.6#4 | A bank is closed for a REFRESH that is due, and a request comes before the REFRESH. May the block open a bank again first? [Q-19](questions.md) says no for a row that had no READ or WRITE. Does the same hold for a row that had one? | Yes. After such a PRECHARGE only PRECHARGE or REFRESH may follow |

## Not confirmed

| What | How to check it |
| --- | --- |
| The bench with `ddr_rules` | Phase 2 |
| The two long waits in full | One run of `t_start_1600` with `power_up_ns` at -1 |
| How much the scoreboard finds without the assertions of the RTL | The planted bugs once more, with these assertions off |
| QDEPTH other than 8 | Phase 2: a second build with another QDEPTH |
| Saturation of the refresh debt and REF_LATE with the block itself | A test with TREFI below TRFC / 4 + 40. The self-test alone has shown the check so far |
| A counter that passes 2 to the power of 32 | A test that sets the counters from outside |
| The other four measures of section 7.2 | D6 |
| Linux, and a run in CI | Push, when the maintainer says so |
