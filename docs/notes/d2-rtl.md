# D2: the RTL of ddr_mc

[日本語](d2-rtl.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-27 · Written by the session that wrote the RTL. No other session and no person has reviewed the RTL, its properties or its benches yet. Codex is [asked to](d2-review-request.md).

The sessions that write the model of the DRAM and `ddr_rules` in D4 do not read this page, `rtl/` or `tests/sims/mc/` ([rules](../../AGENTS.md#who-may-see-what)).

## The blocks

| Block | What it does | Shown by |
| --- | --- | --- |
| [mc_axi](../../rtl/mc_axi.sv) | Takes the bursts, cuts them into one request for each line, holds the data, gives the responses | Simulation of the whole design |
| [mc_map](../../rtl/mc_map.sv) | The place of a line in the DRAM | Formal target, `mc_map` |
| [mc_queue](../../rtl/mc_queue.sv) | The requests in their order, with the number of times that each was passed | Formal target, `mc_queue` |
| [mc_sched](../../rtl/mc_sched.sv) | Chooses the commands of a cycle. Holds `mc_queue` | Two formal targets, simulation of the whole design |
| [mc_bank](../../rtl/mc_bank.sv), eight times | The state and the limits of one bank | Formal target, `mc_waits` |
| [mc_limits](../../rtl/mc_limits.sv) | The limits between banks | Formal target, `mc_waits` |
| [mc_refresh](../../rtl/mc_refresh.sv) | The refresh debt, and the end of the work | Formal target, `mc_refresh` |
| [mc_init](../../rtl/mc_init.sv) | The commands of software | Simulation of the whole design |
| [mc_dfi](../../rtl/mc_dfi.sv) | Puts commands and data into phases | Simulation of the whole design |
| [mc_errlog](../../rtl/mc_errlog.sv), [mc_stats](../../rtl/mc_stats.sv) | The error log and the five counters | Formal target and `mc_errlog`; simulation of the whole design |

The names in the last column that are no blocks are simulations of [tests/sims/sims_ddr_mc.py](../../tests/sims/sims_ddr_mc.py). `python3 tests/sims/run.py --out work/sims` runs them.

## What the specification leaves to the design

| Point | Choice |
| --- | --- |
| Limits | Each limit is a wait in slots, counted from phase 0 of the cycle. A command may go in phase p when its wait is at most p. So a cycle can have up to three commands, and each limit can be met exactly |
| READ and WRITE | The oldest request whose row is open. Requests of the direction of the last command go first while there are any, because a change costs time on the data pins |
| ACTIVATE | Only for the oldest request of a closed bank. So no row is opened in vain |
| MAX_PASS | A request passes all older ones at once, so the oldest one has always been passed most often. When it has reached the limit, nobody else gets a READ or WRITE |
| Refresh | The block uses a time without requests. Once it has closed the banks for a REFRESH, it sends it, even when a request comes meanwhile |
| Buffers | 16 lines and 8 bursts in each direction. A read request enters the queue only when it has a place for its line |
| Write response | It follows the last request of the burst into the queue. This keeps the order of section 5.5 for a read after the response |

## Performance

`ddr_mc_perf` measures section 7.2 under its conditions. The table has six seeds, which change only the random addresses.

| Measure | Limit | Measured |
| --- | --- | --- |
| Latency of a read | 20 | 14 |
| Sequential reads | 1120 | 1037 |
| Sequential writes | 1120 | 1027 |
| Both directions | 1280 | 957 |
| Random reads | 900 | 707 to 759 |
| Longest latency | 250 | 111 to 114 |

All numbers are cycles. The specification calls its limits estimates (section 10.1). They hold, and nothing in the RTL asks for another value.

With the settings of DDR4-2400, for which the specification has no limit, the random reads took 890 to 970 cycles with the same six seeds.

## Formal targets

`python3 scripts/dv.py formal --out <directory>` gave this on a Mac with arm64, in 3 minutes and 31 seconds:

| Target | Samples | Assertions | Covers | Checkers |
| --- | --- | --- | --- | --- |
| `sync_fifo` | 16 | 3 of 3 | 2 of 2 | Both. For `ap_order`, kirimasim-formal alone answered in time |
| `ddr_mc_regs` | 8 | 15 of 15 | 5 of 5 | kirimasim-formal |
| `mc_map` | 4 | 4 of 4 | 2 of 2 | Both |
| `mc_bank` | 2, from any sound state | 11 of 11 | 5 of 5 | Both |
| `mc_limits` | 2, from any sound state | 8 of 8 | 5 of 5 | Both |
| `mc_refresh` | 2, from any sound state | 10 of 10 | 3 of 3 | Both |
| `mc_errlog` | 2, from any sound state | 4 of 4 | 2 of 2 | Both |
| `mc_queue`, with 4 entries | 2, from any sound state | 7 of 7 | 3 of 3 | kirimasim-formal |
| `mc_sched`, with 4 entries | 2, from any sound state | 14 of 14 | 7 of 7 | kirimasim-formal |
| `mc_sched_reset`, with 4 entries | 7, from a reset | 14 of 14 | 7 of 7 | kirimasim-formal |

- A result from any sound state holds after any number of cycles ([guide](../guide/formal-tools.md#from-any-sound-state)). The others say nothing beyond their samples.
- `mc_sched` assumes that the banks and the refresh behave as `am_open`, `am_row`, `am_run`, `am_urgent`, `am_want`, `am_close` and `am_kept` say. No formal target shows that they do. Every simulation of the whole design checks it.
- `mc_sched_reset` exists for the replay. It cannot set the registers of a block inside the target, so a counterexample of `mc_sched` cannot be confirmed in simulation. One from a reset can.
- `kirimasim-unr` answered the five covers of `ddr_mc_regs`: all can be reached. For the two of `sync_fifo` it gave no answer ([G19](tool-gaps.md)).

## Planted bugs

[mutants/](../../mutants/) has one bug for each block with a formal target, eight in all. For each of them the simulation fails with the expected report, and a property breaks with a counterexample that the simulation confirms.

Beside these, 30 more bugs in the blocks were tried once by hand against the bench of the whole design. 29 of them were found, two only after the bench had got checks of `STATUS.BUSY`, and one after it had got a check of the command that follows a PRECHARGE of all banks. The last one changes nothing that can be seen: with or without it, the oldest request of a closed bank is chosen.

## Corrected after the first push

The setting of `ddr_mc_shapes` that was meant to send bursts of up to 256 beats cut each burst at the end of its block of 256 bytes. So no burst had more than 32 beats, and a bug in the upper bits of the length would have passed. `fb188c9` corrects this. The run now fails when no burst has at least 200 beats, and it finds such a bug.

Each run except the measures now also ends with intervals that are shorter than a REFRESH takes. It checks the refresh debt of 9 and `INT_STATUS.REF_LATE`. The RTL needed no change: 23 runs with other seeds and settings passed.

## What the tools do not take

| What | Tool | Way around |
| --- | --- | --- |
| An index that is a signal, inside a property ([G4](tool-gaps.md)) | kirimasim 0.7.4 | Give the selected value a name first |
| Start values for a memory, or for registers of an inner block | The replay | Vectors in place of the memory in `mc_queue`, and the target `mc_sched_reset` |
| Loops, and part selects with a signal as the index | kirimasim-formal-native | `refused_by` in [blocks.toml](../strategy/blocks.toml). kirimasim-formal alone answers |

## Not confirmed

| What | How to check it |
| --- | --- |
| The RTL, the properties and the benches, by somebody who did not write them | A review by another session or a person |
| That the bench does not share a misreading of the specification with the RTL. One session wrote both | The scoreboard, the model of the DRAM and `ddr_rules` of D4 to D6 |
| A reset while bursts are under way | A test of D6. No bench of D2 does it |
| The scheduler and the queue with 8 and 16 entries, in every order of events | Simulation runs them. A formal target with `QDEPTH` at 8 has not been tried |
| The order of the IDs in `mc_axi`, in every order of events | Simulation runs it. There is no formal target |
| That the RTL can be built as a circuit, and how fast it is | Not part of this project |
| Which `TRFC` holds after software has changed it: the one of the time of the last REFRESH, as in the RTL, or the new one | The [review](d2-review-request.md), and a question to the specification if it can be read both ways |
| Enough time for `mc_limits` on a slower machine. In a run on this Mac it took 208 of the 240 seconds that kirimasim-formal-native gets. The workflow Formal of CI passed at `52b1a79` | The next runs of CI |
