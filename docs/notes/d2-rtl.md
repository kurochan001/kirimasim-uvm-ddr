# D2: the RTL of ddr_mc

[日本語](d2-rtl.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-28 · Written by the session that wrote the RTL. Codex has [reviewed](review-d2.md) the state of `fb188c9`. This page describes the state after the [corrections](#after-the-review), which nobody but their author has read.

The sessions that write the model of the DRAM and `ddr_rules` in D4 do not read this page, its figures `mc_*` in `docs/diagrams/`, the reviews of [the figures](review-diagrams.md) and [the schematics](review-schematics.md), `rtl/` or `tests/sims/mc/` ([rules](../../AGENTS.md#who-may-see-what)).

## The blocks

![The blocks of ddr_mc: the registers above, the way from the AXI4 port to the PHY interface in the middle, and the blocks that hold the waits below](../diagrams/mc_blocks.svg)

| Block | What it does | Shown by |
| --- | --- | --- |
| [mc_axi](../../rtl/mc_axi.sv) | Takes the bursts, cuts them into one request for each line, holds the data, gives the responses | Simulations of the whole design |
| [mc_map](../../rtl/mc_map.sv) | The place of a line in the DRAM | Formal target, `mc_map` |
| [mc_queue](../../rtl/mc_queue.sv) | The requests in their order, with the number of times that each was passed | Formal target, `mc_queue` |
| [mc_sched](../../rtl/mc_sched.sv) | Chooses the commands of a cycle. Holds `mc_queue` | Two formal targets, simulations of the whole design |
| [mc_bank](../../rtl/mc_bank.sv), eight times | The state and the limits of one bank | Formal target, `mc_waits`, `mc_limit_covers` |
| [mc_limits](../../rtl/mc_limits.sv) | The limits between banks | Formal target, `mc_waits`, `mc_limit_covers` |
| [mc_refresh](../../rtl/mc_refresh.sv) | The refresh debt, and the end of the work | Formal target, `mc_refresh` |
| [mc_init](../../rtl/mc_init.sv) | The commands of software | Simulations of the whole design |
| [mc_dfi](../../rtl/mc_dfi.sv) | Puts commands and data into phases | Simulations of the whole design |
| [mc_errlog](../../rtl/mc_errlog.sv), [mc_stats](../../rtl/mc_stats.sv) | The error log and the five counters | A formal target each, `mc_errlog`, and simulations of the whole design |

The names in the last column that are no blocks are simulations of [tests/sims/sims_ddr_mc.py](../../tests/sims/sims_ddr_mc.py). `python3 tests/sims/run.py --out work/sims` runs them. The whole design has two benches: `tb_ddr_mc.sv` sends random traffic (`ddr_mc_rand`, `ddr_mc_shapes`, `ddr_mc_perf`), and `tb_ddr_mc_edges.sv` takes one case after the other: commands of software, counters, interrupts, the turn of the read bursts, late write data, and 40 resets during work.

### The way of a request

| Step | Block | A write | A read |
| --- | --- | --- | --- |
| 1 | `mc_axi` | Takes the burst and its data. A line goes on when its data is complete | Takes the burst. A line goes on when the buffer has a place for it |
| 2 | `mc_map` | Gives bank, row and column of the line | The same |
| 3 | `mc_queue` | Holds the request. Once the last one of a burst is in, the burst may be answered. `mc_axi` answers the bursts in the order of their addresses, each when the B channel is free. The request does not wait for that | Holds the request |
| 4 | `mc_sched` | Closes the bank with a PRECHARGE if another row is open, opens the row with an ACTIVATE if it is closed, and sends the WRITE. Each goes when the waits of `mc_bank` and `mc_limits` allow it | The same with a READ |
| 5 | `mc_dfi` | Puts the command into its phase. One cycle before the first slot of the data it asks `mc_axi` for the line | Puts the command into its phase, and says when the data is due |
| 6 | `mc_axi` | Its place is free again | Takes the line from the PHY, and sends the beats when no older burst of the same ID is left |

### Schematics

`scripts/schematic.py` draws these from the RTL. A frame with round ends is a port, a blue one a register with its clock below, and a black one a signal without memory. A thick line has more than one bit. Lines can lie on each other: when a signal goes to one box with several of its bits, such as `line` to `bg`, only one line is seen. The bit positions and the logic are in the RTL. The registers that only the properties use are left out, and so are `clk` and `rst_n` of `mc_map`, which nothing else there needs. The input `overflow` of `mc_errlog` stands without a wire: only the properties use it. The larger blocks are not drawn, since they have too many wires.

`mc_map`, the place of a line:

![Schematic of mc_map: line and mode go to bank group, bank, row and column without a register](../diagrams/mc_schematic_mc_map.svg)

`mc_bank`, the state and the limits of one bank. A wait falls through its box `_left`, a command asks for a new one through `_new`, and the register takes the larger of the two:

![Schematic of mc_bank: the open row, and the three waits until an ACTIVATE, a READ or WRITE, and a PRECHARGE](../diagrams/mc_schematic_mc_bank.svg)

`mc_refresh`, the refresh debt and the end of the work:

![Schematic of mc_refresh: count_q gives the ticks, debt_q counts the refreshes that are due, and after_q keeps the block at work after the disable](../diagrams/mc_schematic_mc_refresh.svg)

`mc_init`, the commands of software:

![Schematic of mc_init: five registers hold the command, its bank, its address and the wait that is left, and the wait makes busy](../diagrams/mc_schematic_mc_init.svg)

`mc_errlog`, the error log:

![Schematic of mc_errlog: four registers keep the address, the ID, the response and the direction of the first refused burst while there is room](../diagrams/mc_schematic_mc_errlog.svg)

`mc_stats`, the five counters:

![Schematic of mc_stats: five counters with the same clear, each with its own event](../diagrams/mc_schematic_mc_stats.svg)

`sync_fifo`, drawn by itself with its default size of 4 words of 8 bits. `mc_axi` has two of them, `u_cut` with 8 words of 37 bits and `u_sent` with 16 words of 4 bits:

![Schematic of sync_fifo: the memory with its two pointers and the count, from which full and empty come](../diagrams/mc_schematic_sync_fifo.svg)

kirimasim reads the RTL and writes what drives what, and the layout is that of kirimasim-vscode 0.1.0. The check `generated` runs `python3 scripts/schematic.py --check`, which needs kirimasim, but neither Node.js nor kirimasim-vscode. It compares the graph of the RTL, without the part of the properties, with the sum in each drawing, and the drawing with a sum of its own. The order of the nodes and wires counts too. It does not draw. A change that leaves this graph as it is passes, such as a minus for a plus or the other clock edge. Draw again after a change of the script or of the layout tools too.

Once, in the directory of kirimasim-vscode under `KIRIMA_TOOLS`, at the commit of [tools.lock.json](../../tools.lock.json):

```sh
npm ci --omit=dev --ignore-scripts
```

Then, in this repository:

```sh
python3 scripts/schematic.py
```

Codex has [compared](review-schematics.md) the seven drawings with the RTL and found no connection missing. Its seven points about the check and this text are corrected.

## What the specification leaves to the design

| Point | Choice |
| --- | --- |
| Limits | Each limit is a wait in slots, counted from phase 0 of the cycle. A command may go in phase p when its wait is at most p. So a cycle can have up to three commands, and each limit can be met exactly |
| READ and WRITE | The oldest request whose row is open. Requests of the direction of the last command go first while there are any, because a change costs time on the data pins |
| ACTIVATE | Only for the oldest request of a closed bank. So no row is opened in vain |
| MAX_PASS | A request passes all older ones at once, so the oldest one has always been passed most often. When it has reached the limit, nobody else gets a READ or WRITE |
| Refresh | The block uses a time without requests. Once it has closed the banks for a REFRESH, it sends it, even when a request comes meanwhile |
| Buffers | 16 lines and 8 bursts in each direction. A read request enters the queue only when it has a place for its line |
| Read data | The bursts of different IDs take turns by the burst, not by the beat. Once the last beat of a burst is on its way, the next place comes first |
| Write response | It follows the last request of the burst into the queue. This keeps the order of section 5.5 for a read after the response |

The first row of the table, with a `TRCD` of 11:

![An ACTIVATE in phase 2 of cycle 0. The wait of its bank is 9, 5 and 1 in the next three cycles, so the READ goes in phase 1 of cycle 3](../diagrams/mc_slots.svg)

## Performance

`ddr_mc_perf` measures section 7.2 under its conditions. The table has six seeds, which change only the random addresses.

| Measure | Limit | Measured |
| --- | --- | --- |
| Latency of a read | 20 | 14 |
| Sequential reads | 1120 | 1037 |
| Sequential writes | 1120 | 1027 |
| Both directions | 1280 | 957 |
| Random reads | 900 | 719 to 745 |
| Longest latency | 250 | 104 to 132 |

All numbers are cycles. The specification calls its limits estimates (section 10.1). They hold, and nothing in the RTL asks for another value.

With the settings of DDR4-2400, for which the specification has no limit, the random reads took 925 to 968 cycles with the same six seeds.

The ranges of the last two rows differ from those before the review because the bench now draws other addresses. With the RTL from before the review, the new bench gives the same values, tried with two of the seeds.

## Formal targets

`python3 scripts/dv.py formal --out <directory>` gave this on a Mac with arm64, in 2 minutes and 40 seconds:

| Target | Samples | Assertions | Covers | Checkers |
| --- | --- | --- | --- | --- |
| `sync_fifo` | 16 | 3 of 3 | 2 of 2 | Both |
| `ddr_mc_regs` | 8 | 15 of 15 | 5 of 5 | kirimasim-formal |
| `mc_map` | 4 | 4 of 4 | 2 of 2 | Both |
| `mc_bank` | 2, from any sound state | 11 of 11 | 5 of 5 | Both |
| `mc_limits` | 2, from any sound state | 9 of 9 | 5 of 5 | Both, but `ap_sound` from kirimasim-formal alone in one run |
| `mc_refresh` | 2, from any sound state | 11 of 11 | 3 of 3 | Both |
| `mc_errlog` | 2, from any sound state | 4 of 4 | 2 of 2 | Both |
| `mc_stats` | 2, from any state | 7 of 7 | 2 of 2 | Both |
| `mc_queue`, with 4 entries | 2, from any sound state | 8 of 8 | 3 of 3 | kirimasim-formal |
| `mc_sched`, with 4 entries | 2, from any sound state | 17 of 17 | 7 of 7 | kirimasim-formal |
| `mc_sched_reset`, with 4 entries | 7, from a reset | 17 of 17 | 7 of 7 | kirimasim-formal |

- A result from any sound state holds after any number of cycles ([guide](../guide/formal-tools.md#from-any-sound-state)). The others say nothing beyond their samples.
- `mc_sched` assumes that the banks and the refresh behave as `am_open`, `am_row`, `am_run`, `am_urgent`, `am_want`, `am_close` and `am_kept` say. No formal target shows that they do. Every simulation of the whole design checks it.
- `mc_sched_reset` exists for the replay. It cannot set the registers of a block inside the target, so a counterexample of `mc_sched` cannot be confirmed in simulation. One from a reset can.
- `kirimasim-unr` answered the five covers of `ddr_mc_regs`: all can be reached. For the two of `sync_fifo` it gave no answer ([G19](tool-gaps.md)).

## Planted bugs

[mutants/](../../mutants/) has 38 bugs of the RTL: the one of the FIFO, which comes with the template, eight of D2, and 29 that the review, its answers, the later looks and D5 led to. For each of them the simulation fails with the expected report. 20 also break a property, with a counterexample that the simulation confirms. For the two bugs of `mc_sched` that counterexample comes from the target `mc_sched_reset`.

Before the review, 30 more bugs in the blocks were tried once by hand against the bench of the whole design. 29 of them were found, two only after the bench had got checks of `STATUS.BUSY`, and one after it had got a check of the command that follows a PRECHARGE of all banks. The last one changes nothing that can be seen: with or without it, the oldest request of a closed bank is chosen.

## Corrected after the first push

The setting of `ddr_mc_shapes` that was meant to send bursts of up to 256 beats cut each burst at the end of its block of 256 bytes. So no burst had more than 32 beats, and a bug in the upper bits of the length would have passed. `fb188c9` corrects this. The run now fails when no burst has at least 200 beats, and it finds such a bug.

Each run except the measures now also ends with intervals that are shorter than a REFRESH takes. It checks the refresh debt of 9 and `INT_STATUS.REF_LATE`. The RTL needed no change: 23 runs with other seeds and settings passed.

## After the review

The [review](review-d2.md) has 21 points: 1 about the design, 17 about the checks, 2 questions and 1 about this page. This is what became of them.

| # | What was changed |
| --- | --- |
| 1 | `mc_axi`: after the last beat of a burst, the search for the next one starts one place further. Before, short bursts could keep all others out for ever. `ap_turn` says it in every simulation, and `ddr_mc_edges` repeats the case of the review, with the manager ready in every cycle, every second, third and fourth one |
| 2 | Four bursts of 256 beats: a read and a write that begin in each half of a line. The run fails when one of them is not accepted |
| 3 | A response must come after the last beat of its own burst. `ddr_mc_edges` holds the data back |
| 4 | The scoreboard compares the data and the mask of each WRITE with its request, and each beat of read data with one position in the order of the writes. Each performance run checks its data too |
| 5 | Strobes only in the lanes of the beat, for refused bursts too |
| 6 | All bits of the command are looked at for unknown values, and bit 16 of an ACTIVATE must be 0 |
| 7 | All four operations with the waits 0, 1, 7, 255, 256 and 4095: exactly one command, its phase, and the first and last cycle of `STATUS.BUSY` |
| 8 | Each interrupt, masked and enabled, within its 2 cycles, and a clear in the cycles around the event |
| 9 | All five counters against the pins, within 3 cycles, and the clear. `mc_stats` is a formal target now, with the wrap |
| 10 | The bench counts the refresh debt by itself, and looks at a deadline before it starts the next one. It also checks the debt when software stops the block during work |
| 11 | `mc_queue`: the request that the properties follow is chosen freely, no longer by its slot. `ap_new` compares each stored entry with what came in |
| 12 | `mc_sched`: `ap_request` compares each READ and WRITE with the request that leaves the queue, `ap_act_row` the row of an ACTIVATE. `ap_oldest_on` says that the oldest request gets a command or is passed, when no limit holds it back |
| 13 | `mc_bank` and `mc_limits`: the properties look at the waits at the ports. `mc_waits` counts 87 cases of one limit and one phase, and fails when one is missing |
| 14 | `mc_refresh`: `ap_interval` compares the interval with a counter of its own. The unit bench also has the intervals 4096, 4097 and 8191 |
| 15 | `mc_map`: the cover compares the bits in one order, and asks for two different lines |
| 16 | `ap_wready` and both benches look at `WREADY` in every cycle, also without data |
| 17 | `ddr_mc_edges` resets the block 40 times: during data, held responses, the wait of a software command and while a refresh is due |
| 18 | The performance run checks the conditions of section 7.1, and starts the measure of both directions at the earlier of the two addresses. Runs outside these conditions have a label |
| 19 | Answered by the maintainer on 2026-12-28: a read request waits from the handshake of its address, a write request from that of its last beat. Section 1.4 of the specification says so now. The RTL stays as it is. The bench held a write for waiting from its address on. It now follows the definition, has a run with slow write data, and finds a planted bug that holds a refresh back for such a write |
| 20 | Answered on the same day: after a REFRESH holds the `TRFC` of the time of that REFRESH. Section 5.7 says so now. The RTL stays as it is |
| 21 | The count of the planted bugs above |

The faults that the review names, and some like them, were planted one by one: 23 in all. Each of them is found now. That says something about these faults only.

Two more things came up during the corrections. A reset while a refresh is due was reached with only some of the seeds, so the bench now waits for this case. And the scoreboard saw requests to one line change places only when almost all requests went to one line, so `ddr_mc_shapes` has such a run.

Not taken up yet are the proposals of the review beyond its points: properties for the control of `mc_axi`, `mc_init` and `mc_dfi`, and one for the deadline of a REFRESH across `mc_refresh` and `mc_sched`. Simulations check these today.

### After the second look

Codex [looked at the corrections](review-d2.md#second-look-2026-12-28) on 2026-12-28. It found no new fault of the design, and five more weak checks. This is what became of them.

| # | What was changed |
| --- | --- |
| 22 | The deadline of a REFRESH ends with the command at the pins, and no longer when the debt falls. It also takes the `TRFC` of the REFRESH before, and not the current one. A planted bug lets the debt fall in time and sends the command in the cycle 41 |
| 23 | The scoreboard looks for one order that suits the reads and the writes together: the order of the addresses in each direction, a response that came before an address, and the commands to each line. A planted bug lets two writes change places. Only two new runs, with single beats to 16 lines, find it by this check |
| 24 | `mc_queue`: the properties look at the ports, and not at the vectors behind them. A bug of the port alone breaks `ap_new` and `ap_sound` |
| 25 | `mc_stats`: `ap_reset` asks for five zeros after a reset, and `ddr_mc_edges` reads all five counters after one |
| 26 | A run with `+PERF` compares the registers with the reset values of section 4.2, written into the bench, and the return of each line with the one of its last slot. With `+TREFI=1800`, or with a PHY that returns a line one cycle too late, the run fails |

`mc_checks` tries the judgements of 22 and 23 by themselves. The one of the order is compared with a search through all pairs, in 3000 random cases. The four commands of the review are one case more, and so are the same four with the writes in the order that makes them legal.

Two hints of the second look are taken up too. `TRFC` changes while the block is idle, from 64 to 300 and from 300 to 64, and the next enable follows at once. A planted bug that comes to rest before the end of `TRFC` breaks the limit in both runs. The clear of an interrupt at the time of its event is now tried for all three sources.

### After the third look

Codex [looked again](review-d2.md#third-look-2026-12-28) on the same day, found no new fault of the design, and named five points of the bench. This is what became of them.

| # | What was changed |
| --- | --- |
| 27 | The search for one order also takes the limit on passes. At each command, the requests of the other direction that have theirs and stand behind may only be so many as the limit still allows. A planted bug, `sched_pass_one_way`, breaks the limit between a read and a write alone |
| 28 | With a REFRESH in the cycle c, the first cycle with the lower debt has to be one of c - 3 to c. The bench had one cycle less before and one more after. `refresh_debt_after_command` is the planted bug |
| 29 | The performance run reads `REFRESH` back before the last measure, and compares it with the settings that section 7.2 names |
| 30 | The old check of a READ against a write that had its response is gone. The search for one order says the same, without a wrong report when both come at one edge |
| 31 | The bench counts the requests that wait at the edges, and looks at the count between two edges. So the order of its processes does not matter |

`mc_checks` compares the search with another one through a grid of reads and writes, in 6000 random cases, 3000 of them with a limit of 0 to 2 passes. It also tries both sides of each window of 28 and 31.

## A fault that the bench of D5 found

After a disable and a quick enable, the fourth ACTIVATE after the last one of before could come 62 clocks after it, with `TFAW` at 63. The session of D5 found this on 2026-12-28 with the first test that looked for it.

- The cause: `mc_limits` dropped its waits when `run` became 0. Section 5.1 names `TRC`, `TRP` and `TRFC` as what the block waits for before it hands over. The session of the RTL took this for all limits, but 5.7 holds without an exception.
- Why nothing had found it: `mc_waits` forgot the commands of before at the same moment, so the block and its bench shared the misreading. The properties looked only at the time while `run` is 1. The bench of the whole design had the right check, but its enable never came soon enough.
- The correction: the waits run on while `run` is 0, with the limits of the time of their commands. Nothing changes in the steps of section 5.1 or in `STATUS.BUSY`.
- The checks: the properties of `mc_limits` hold in every cycle now, and `ap_runs_down` says that no wait loses more than the 4 slots of a cycle. `mc_waits` has pauses of 1 to 6 cycles, in which the limits may change, and counts 105 cases in place of 87. `ddr_mc_again` lets software try the enable again until the block takes it. Its least distance was 62 with the old block and is 63 now. The old fault is a planted bug, `limits_lost_at_rest`.

`TFAW` at 63 is far above the 28 and 36 of section 5.3. By a count of the least limits, the other limits between the banks cannot break this way in the whole design. `mc_waits` tries them all in the block.

## After the fourth look

Codex [looked at both corrections](review-d2.md#fourth-look-2026-12-28) on the same day. It found no further fault of the design, and three points of the checks.

| # | What was changed |
| --- | --- |
| 32 | The properties of `mc_limits` compare the waits with the limits of the cycle before. So they hold in the cycle of a change too, and need no exception. `ap_exact` now says that the port for an ACTIVATE is at least as long as both of its waits. `mc_waits` also goes through the 2304 cases of a changed `TFAW` that the review lists. The planted bug `limits_window_hidden` is its counterexample |
| 33 | The bench of the design keeps for each command the limits of its time, and of two obligations the longer one. In one round of three, `ddr_mc_again` changes a timing register before the quick enable, up or down |
| 34 | The bench follows section 5.6: a REFRESH has to be next after a PRECHARGE of a row without a READ or WRITE, and after one while no request waits and the block is enabled. A PRECHARGE of all banks for a request is legal. A new run of `ddr_mc_rand` has few requests, since only then does one come between such a PRECHARGE and its REFRESH. `sched_opens_before_refresh` is the planted bug |

`mc_checks` tries the judgements of 33 and 34 by themselves. `ddr_mc_edges` has five runs in place of one, since the one took longer than the 300 seconds of a simulation on the Linux system of CI.

### After the fifth look

Codex [looked at these corrections](review-d2.md#fifth-look-2026-12-28) on the same day, found no short wait in the design, and named two more points of the checks.

| # | What was changed |
| --- | --- |
| 35 | Whether a PRECHARGE is for a REFRESH now depends on the requests of its own cycle. The bench had used those of the cycle before. `mc_checks` tries a request that comes before, with and after the PRECHARGE, in both orders of the processes |
| 36 | The property `ap_sums` at the top compares the three sums of `CWL`, 4 and another limit with the registers. The properties of the blocks cannot see a wrong sum. A new run of `ddr_mc_rand` uses the longest sums and has to meet each of them exactly. `top_twtr_short` is the planted bug |

Codex [repeated the cases of both points](review-d2.md#follow-up-on-35-and-36-2026-12-28) with these corrections, and found both gaps closed. It then found one more point of the bench (37): the end of the work ended the duty to refresh after a PRECHARGE, against the answer to [Q-38](questions.md). The duty now lasts over a disable, and the first command of the block after it decides. `mc_checks` tries both possible commands. Its last point (38) asked for the same in the bench itself: `ddr_mc_again` has a third run, which takes the duty through the end of the work and a command of software, up to the REFRESH or to an ACTIVATE that has to be reported. It judges the first command of the block in the cycle of that command (39), and finds both faults that the bench had here. The design closes a row only for a refresh that is due, so it never gets there. Two properties say so now, as the review asked: `ap_why` of `mc_sched` names the reasons to close a row, and `ap_due` of `mc_refresh` says that a REFRESH is wanted only with a debt. `refresh_wanted_early` is the planted bug.

### After the review of D5

The [review of D5](review-d5.md) planted a fault in the wiring of the counters, which counts one cycle too many when the block becomes idle, and all 46 tests of the bench passed. `ddr_mc_edges` of D2 finds this fault: it counts the cycles with BUSY inside the block for itself, and compares `STAT_CYCLES` with this count. A second fault of the same wiring, a REFRESH of software that `STAT_REF` leaves out, passed there. `ddr_mc_rand`, `ddr_mc_again`, `ddr_mc_shapes` and `t_counters` of D5 find it. `ddr_mc_edges` checked this counter only with the refreshes of the block. It now sends three REFRESH commands of software and reads the counter after each. The planted bug `stats_software_refresh` stays. The RTL has not changed.

## What the tools do not take

| What | Tool | Way around |
| --- | --- | --- |
| An index that is a signal, inside a property ([G4](tool-gaps.md)) | kirimasim 0.7.4 | Give the selected value a name first |
| Start values for a memory, or for registers of an inner block | The replay | Vectors in place of the memory in `mc_queue`, and the target `mc_sched_reset` |
| Loops, and part selects with a signal as the index | kirimasim-formal-native | `refused_by` in [blocks.toml](../strategy/blocks.toml). kirimasim-formal alone answers |

## Not confirmed

| What | How to check it |
| --- | --- |
| The way of the three sums at the top from the registers to the blocks. Codex has compared the sums themselves with a reference for all 64,800 legal settings | A formal target with the registers and the sums |
| That the bench does not share a misreading of the specification with the RTL. One session wrote both | The scoreboard, the model of the DRAM and `ddr_rules` of D4 to D6 |
| The scheduler with 16 entries, in every order of events | Simulation runs it. In a trial on 2026-12-28 with kirimasim-formal alone, all properties and covers of the queue with 8 and 16 entries and of the scheduler with 8 held, with up to 21 minutes for a target. With 16, the 17 properties of the scheduler held, but 4 of its 7 covers were not reached in 20 samples. That is no pass |
| After how many cycles a request is served at the latest | No property gives a number. The performance run measures the longest latency under the conditions of section 7.1 |
| The order of the IDs in `mc_axi`, in every order of events | Simulation runs it. There is no formal target |
| That the RTL can be built as a circuit, and how fast it is | Not part of this project |
| Enough time for `mc_limits` on a slower machine. On this Mac it took 136 to 208 of the 240 seconds that kirimasim-formal-native gets, and `mc_refresh` 132. The workflow Formal of CI passed at `52b1a79`, before the corrections, and at `98884d3`. Since D6 the covers show each limit in each phase, and those of `TRFC` need 19 samples. There kirimasim-formal-native uses up its 240 seconds and misses three or four of the 36 covers. kirimasim-formal reaches all of them, in 61 to 68 seconds while other work ran | The next runs of CI |
