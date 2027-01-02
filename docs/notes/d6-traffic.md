# Record of step D6: traffic, performance and refresh

[日本語](d6-traffic.ja.md) · This English text is the main version; where the two differ, this text holds.

Checked with: kirimasim 0.7.5, UVM 2020.3.2.

This record covers the tasks T-20 and T-22 of the [plan workbook](../../vplan/ddr_mc_plan.xlsx): 23 items of the priorities 2 and 3 for the bursts, the order, the data to the PHY, unusual limits, the refresh, random traffic and the performance. ORD-02 has a stronger test, and CMD-04 a second one. One session wrote the tests on the [bench of D5](d5-bench.md). It has read the RTL, the models and the checkers, and it has changed none of them.

All 23 items have a test, and each passes. The tests found no fault of the block, the models or the checkers.

## The tests

A test ends with an error when one of its goals did not happen. The goals are the column "To cover" of its item. The scoreboard, the two `ddr_rules` and the assertions judge every test. Many tests also compare with an account of their own, which they take from the ports.

| Test | Items | What it does |
| --- | --- | --- |
| `t_read_after_write` | ORD-02 | Changed: in a part of the rounds the block serves a stream of reads while the read after the write waits |
| `t_ids` | AXI-04 | The order of the bursts with one ID. The first half has two IDs, and the second half has eight different ones in any eight bursts |
| `t_data_first` | AXI-06 | Write data 0, 1, 10 and 100 cycles before its address, and addresses during the data of the burst before |
| `t_early_response` | AXI-07 | A response comes after its last beat and before its WRITE, also while an urgent refresh holds every WRITE back |
| `t_eight_open` | AXI-08 | Twelve reads and twelve writes are offered at once, and the manager takes no answer at first. Eight of each are taken |
| `t_no_answers_taken` | AXI-10 | The manager takes no read data for ten intervals of the refresh, then no responses, then neither. The refresh goes on |
| `t_long_waits` | AXI-11 | Counts how long each VALID of the manager waits, in random traffic, behind a long stream of the other direction, and behind many short reads |
| `t_refused_between` | BAD-02 | One burst of four is refused, and there are three IDs, so refused and served bursts of one ID wait for each other |
| `t_write_after_read` | ORD-03 | A write to the line of a read, at a chosen distance from the handshake of its last beat. The read has the old data |
| `t_same_line_writes` | ORD-04 | Eight bursts to the same two lines, each with another ID and with holes in its strobes |
| `t_same_lines` | ORD-05 | 2,000 bursts to eight lines. Then two writes to two lines, and two reads of them in the other order |
| `t_open_rows` | CMD-02 | A bank stays open for more than 1,000 cycles, without work and with work in other banks. Then its row is used again |
| `t_in_order` | CMD-05 | Random traffic with MAX_PASS 0 |
| `t_most_passes` | CMD-04 | Six or seven writes wait while reads of the open rows pass each of them exactly MAX_PASS times: 255, and a value of 128 to 254 |
| `t_write_bytes` | PHY-02 | Lines with 16 different bytes at random places. The test reads them in the model of the DRAM and not through the block |
| `t_phy_delays` | PHY-04 | The same bursts with other delays of the PHY, also with a new delay from line to line |
| `t_stalled_buffer` | PHY-05 | Reads without a gap, and RREADY goes to 0 at each distance from 1 to 40 cycles after the first READ |
| `t_any_limits` | LIM-06 | 20 settings of the limits with 200 bursts each, and TRFC and TFAW that change between a disable and the next enable |
| `t_refresh_alone` | REF-05, REF-03 | `mc_refresh` alone, in the build `refresh_alone`. The test chooses the cycle in which a refresh is retired |
| `t_postpone_all` | REF-03 | Requests wait all the time, for each value of POSTPONE |
| `t_lost_refreshes` | REF-06 | TREFI 64 and TRFC 1023 for 40 intervals. Refreshes get lost, and REF_LATE is cleared while the debt is 9 |
| `t_random_device` | RND-01 | 1,000 random bursts on the DRAM of section 5.3 |
| `t_random_sizes` | RND-01 | The three sizes of the memory in one run, each with a shorter tREFI |
| `t_sequential_reads`, `t_sequential_writes` | PERF-02 | 64 reads of 16 beats from the address 0 on, and the same bursts as writes |
| `t_random_reads` | PERF-04 | 256 reads of one line each, anywhere in the memory |
| `t_longest_latency` | PERF-05 | A stream of reads with POSTPONE 0, so each interval that ends holds up the reads that the block has just taken |

`env.waits` counts the waits of the manager in every test of the bench, and not only in `t_long_waits`. Its limit is 4,000 cycles.

## Choices

| Choice | Reason |
| --- | --- |
| `ddr_mc_follow` keeps an account of bursts, requests, rows and refreshes from the ports alone. It judges nothing | The goals of a test need the state of the block, and the scoreboard shall not be the source of the goals that show its own work |
| `t_lost_refreshes` accepts a REF_LATE of 0 after a REFRESH when an interval ends in the cycle of the REFRESH or up to 3 cycles before it | By 5.8#2 a refresh that is retired on the edge that ends an interval leaves the debt at 9. Then the debt does not reach 9 again, and 5.8#9 sets nothing. The ports do not show the edge. In every other round a REF_LATE of 0 is an error. Each run has seven rounds with a debt of 9: two accept a 0, and five do not |
| `t_any_limits` changes TRFC as soon as STATUS.BUSY is 0 and enables the block at once | This is the decision on LIM-06. By 5.1#8 the block is busy until the old TRFC is over, so only a greater TRFC can still be under way. The test asks that the enable comes within it |
| `t_random_device` gives one burst of four a planned length, start and direction, and refuses one of eight for a planned reason. All others are random | With random choices alone a seed could miss a form |
| `t_random_device` has POSTPONE of 0 to 7 by the seed, and its disable with a refresh due asks for a debt of 1 or more | The high debts with each kind of traffic belong to EN-09 and REF-09 |
| `t_most_passes` lets reads pass writes. The requests that wait are writes whose response has come before the first read | By 5.5 these reads stand behind the writes, so each pass counts for 5.6#7. In one direction a request cannot be passed so often, because the block has room for 16 lines of a direction and a line that waits keeps its place |
| The limits of section 7.2 are in no test | The runner kirimasim-regress compares the measured values with the item table, see [the limits of performance](#the-limits-of-performance) |

## What was run

All runs were on macOS (Apple silicon), with at most 6 at a time. "The joined tree" is the branch of this session on `657b525`, which has the covergroups and assertions of the [coverage session](d6-coverage.md). Its RTL is that of `6fb8604`.

| What | Result |
| --- | --- |
| `t_lost_refreshes`, `t_postpone_all`, `t_refresh_alone`, `t_any_limits`, `t_phy_delays`, `t_write_bytes`, `t_stalled_buffer`, `t_random_device` and `t_random_sizes` on the RTL of `6fb8604`, seeds 1 to 5 | All 45 runs pass |
| The other tests of the table on the RTL of `fe77539`, seeds 1 to 5. `t_random_reads` and `t_longest_latency` with the seeds 1 to 10 | All runs pass |
| `t_random_device` and `t_random_sizes` in their last form on the joined tree, with coverage, seeds 1 to 5 | All 10 runs pass |
| `t_most_passes` on the joined tree, with coverage, seeds 1 to 5 | All 5 runs pass |
| The other 24 tests of the table on the joined tree, with coverage, seeds 1 and 2 | All 48 runs pass |
| The 74 other tests of the bench on the joined tree, seed 1 | 72 pass. `t_software_wait` and `t_count_wrap` fail, and they fail on `295b5c8` too, see [below](#what-the-tests-found) |
| `ddr_scoreboard`, the self-test of the scoreboard | Passes |
| Unit tests of the scripts, on the joined tree | 401 tests. One of them fails, for 15 patches whose item names no test yet, see [Not confirmed](#not-confirmed). All others pass |

Processor time of one run, in seconds, over the seeds 1 to 5:

| Test | Least | Most |
| --- | --- | --- |
| `t_read_after_write` | 15 | 16 |
| `t_ids` | 6 | 11 |
| `t_data_first` | 5 | 9 |
| `t_early_response` | 6 | 9 |
| `t_eight_open` | 3 | 7 |
| `t_no_answers_taken` | 21 | 33 |
| `t_long_waits` | 7 | 21 |
| `t_refused_between` | 15 | 23 |
| `t_write_after_read` | 5 | 9 |
| `t_same_line_writes` | 7 | 8 |
| `t_same_lines` | 21 | 24 |
| `t_open_rows` | 17 | 18 |
| `t_in_order` | 10 | 28 |
| `t_sequential_reads`, `t_sequential_writes` | 3 | 6 |
| `t_random_reads` | 5 | 6 |
| `t_longest_latency` | 11 | 19 |

Other programs kept the machine busy while the tests below ran, with a load of 70 to 165 on 18 cores. The tests that ran before too took two to three times as long as then, so these numbers are upper bounds. RND-01 fixes the 1,000 bursts of `t_random_device`:

| Test | Least | Most |
| --- | --- | --- |
| `t_write_bytes` | 7.0 | 7.7 |
| `t_phy_delays` | 43.4 | 52.3 |
| `t_stalled_buffer` | 24.3 | 26.1 |
| `t_any_limits` | 78.0 | 83.2 |
| `t_refresh_alone` | 2.4 | 3.4 |
| `t_postpone_all` | 43.3 | 45.7 |
| `t_lost_refreshes` | 10.5 | 11.2 |
| `t_most_passes` | 16.8 | 17.6 |
| `t_random_device` | 73.4 | 90.1 |
| `t_random_sizes` | 74.0 | 92.6 |

## What the random tests reach

The covergroups of the [coverage session](d6-coverage.md), merged over the seeds 1 to 5 of `t_random_device` and `t_random_sizes`. Both tests together reach 888 of 901 lines and 555 of 568 branches of the design.

| Covergroup | Bins hit |
| --- | --- |
| AXI-12, BAD-03, CMD-07, EN-09 and the banks of REF-09 | All |
| MAP-03, the banks | 82 of 86 |
| MAP-03, the bits of the address | 424 of 427 |
| ORD-07 | 27 of 33 |
| REF-09 | 19 of 24 |
| LIM-08 | 161 of 186 |
| PHY-06 | 25 of 42 |
| LIM-09 | 132 of 298 |
| ACC-05 | 16 of 36 |

- The first form of the two tests never reached some banks, because every patch of addresses began at the bank 0 of a group. It had 73 of the 86 banks, with the seeds 1 to 5 of `t_random` too. Now each part of a test begins one bank further.
- The goals of this session do not ask for the open bins. By the record of the coverage session, the tests of D5 fill MAP-03, ORD-07 and ACC-05 as far as they can be reached, and its own directed tests are there for PHY-06, LIM-08, LIM-09 and REF-09.

The counters of passes in [mc_queue.sv](../../rtl/mc_queue.sv) have 8 bits for each of the 8 places. Without `t_most_passes` the tests of this session reach at most 63 passes, and `t_passes` has 40 bursts in a stream. With it every bit of the places 0 to 6 changes in both directions. The places hold the requests in the order of section 5.5, so behind the place 7 there is none that could pass it (5.6#7), and its 8 bits stay 0.

## The limits of performance

A test writes its value to `measurements.json`. The runner kirimasim-regress compares it with a limit only when the row of the item table has a rule in the column Measurements. On `6fb8604` no row had one, also not PERF-01 and PERF-03, so no tool judged these two limits. The rules for the five items are part of the rows that this session proposes.

With these rules in a copy of the table, the runner gave these verdicts. The three slower designs were made by hand in copies, and no patch in `mutants/` stands for them: a test passes on them, and only the limit can fail.

| Item | Result | Limit | The design | No request passes the oldest one | Longer limits | Slow columns |
| --- | --- | --- | --- | --- | --- | --- |
| PERF-01 | `read_latency` | 20 | 14 | 14 | 14 | 14 |
| PERF-02 | `sequential_reads` | 1120 | 1037 | 1037 | 1039 | 1931, fails |
| PERF-02 | `sequential_writes` | 1120 | 1027 | 1027 | 1027 | 1896, fails |
| PERF-03 | `both_directions` | 1280 | 957 | 957 | 1453, fails | 2826, fails |
| PERF-04 | `random_reads`, seeds 1 to 5 | 900 | 701 to 732 | 773 to 843 | 1020 to 1024, fails | Not run |
| PERF-05 | `longest_latency`, seeds 1 to 3 | 250 | 108 to 118 | 112 to 123 | 267 to 280, fails | Not run |

- "Longer limits" is a design whose block `mc_limits` gets TRRD 15, TFAW 63, TCCD_L 15 and a TRFC that is 600 clocks longer. "Slow columns" is one that leaves 15 clocks between any two READs or two WRITEs. Both keep every rule, so the value alone makes the runs fail, with one exception: with slow columns `t_sequential_reads` lasts into the next refresh, and the test itself reports this with `PERF_CONDITIONS`.
- PERF-02 reacts to slow columns, but not to longer limits. The port needs 1,024 cycles for 1,024 beats, and the DRAM gives a line in half of the time that the port needs for it.
- A scheduler in which no request passes the oldest one keeps every limit of section 7.2. So these limits do not show a loss of the reordering. `t_passes` of D5 does: on this design it ends with `PASSES` and two open goals.

## Planted bugs

`scripts/mutate.py` detected each bug below with the seed 1, except where the table says "by hand". The column "Seeds" has the seeds that were tried by hand on a copy with the bug. Every one of them found it.

| Patch | Item | Found by | Seeds | ID |
| --- | --- | --- | --- | --- |
| `queue_read_overtakes` | ORD-02 | `t_read_after_write`, `t_same_lines` | 1 to 5, and 1 and 2 | SCB_ORDER, READ_AFTER_WRITE, CROSSED |
| `axi_same_id_order` | AXI-04 | `t_ids` | 1 to 3 | SCB_DATA |
| `axi_wready_early` | AXI-06 | `t_data_first` | 1 to 3 | SCB_READY |
| `axi_response_waits` | AXI-07 | `t_early_response` | 1 to 3 | GOAL_OPEN |
| `axi_ninth_burst` | AXI-08 | `t_eight_open` | 1 to 3 | NINTH_BURST, SCB_READY |
| `refresh_waits_for_answers` | AXI-10 | `t_no_answers_taken` | 1 to 3 | SCB_REFRESH_TIME, ACCOUNT |
| `axi_reads_wait` | AXI-11 | `t_long_waits` | 1 to 5 | WAIT_LONG |
| `axi_turn_lost` | AXI-11 | `t_long_waits` | 1 to 5 | SCB_DEADLINE |
| `axi_refused_first` | BAD-02 | `t_refused_between` | 2, 3 | SCB_RESP, SCB_DATA |
| `axi_read_from_buffer` | ORD-03 | `t_write_after_read` | 1 to 5 | SCB_DATA, WRITE_AFTER_READ |
| `axi_low_strobes_kept` | ORD-04 | `t_same_line_writes` | 1 to 3 | SCB_WRDATA, MIRROR |
| `sched_closes_unused` | CMD-02 | `t_open_rows` | 1, 2 | SCB_REASON |
| `sched_one_pass_more` | CMD-05 | `t_in_order` | 1 to 3 | SCB_PASS, OUT_OF_ORDER |
| `axi_bytes_swapped` | PHY-02 | `t_write_bytes` | 1 to 3 | COLUMN, SCB_WRDATA |
| `axi_few_lines_sent` | PHY-04 | `t_phy_delays` | 1, 2 | AXI4_MGR_STUCK |
| `axi_read_without_room` | PHY-05 | `t_stalled_buffer` | 1 to 3 | SCB_DATA |
| `top_twtr_short` | LIM-06 | `t_any_limits`, by hand | 1 to 5 | TWTR_L of both checkers |
| `refresh_urgent_late` | REF-03 | `t_postpone_all`, `t_refresh_alone` | 1 to 3, and 1 | DEBT, NOT_STOPPED, DEADLINE, SCB_URGENT, URGENT_CMD |
| `refresh_edge_lost` | REF-05 | `t_refresh_alone` | 1 to 3 | REFRESH_ACCOUNT, REFRESH_URGENT, REFRESH_WANTED, REFRESH_LATE |
| `refresh_late_again` | REF-06 | `t_lost_refreshes` | 1 to 3 | REF_LATE, SCB_REGISTER |
| `axi_line_129_lost` | RND-01 | `t_random_device`, `t_random_sizes` | 1 to 3 | AXI4_MGR_STUCK |
| `queue_passes_seven_bits` | CMD-04 | `t_most_passes` | 1 to 3 | SCB_PASS, PASSED_TOO_OFTEN, `ap_max_pass` |
| `queue_passes_move_short` | CMD-04 | `t_most_passes` | 1 to 3 | SCB_PASS, PASSED_TOO_OFTEN, `ap_sound` |

- `axi_wready_early`, `axi_turn_lost`, `sched_one_pass_more`, `top_twtr_short` and `refresh_edge_lost` are older patches. Their heads name another check, and that stays as it is.
- `limits_window_hidden` is not found by `t_any_limits`. The test makes TFAW shorter 16 times in a run while the window of 63 clocks is still open. But over a disable and an enable the next ACTIVATE came at least 76 clocks after the fourth one before it, so the window was over. The simulation `mc_waits`, which the patch names, finds it.
- The two patches `queue_passes_*` show only above 127 passes. `t_passes` with the seeds 1 and 2 passes on `queue_passes_seven_bits`. Only the rounds with two banks find `queue_passes_move_short`.
- A write that overtakes a waiting read of its line breaks no rule by 5.5#7 and 5.5#8, although the RTL never does it. So there is no such patch for ORD-03.

## What the tests found

- No fault of the block, of the models or of the checkers.
- Two tests of the registers session fail since the assertions of the coverage session are in the same tree, without the tests of this session too. `t_software_wait` sends two REFRESH commands closer than TRFC on purpose, and `ap_refreshes_apart` reports them. `t_count_wrap` sets the counters to FFFF_FFFE, and `ap_count_near` reports the jump. In both the test does what its item asks. This session has changed neither. The coverage session has corrected both assertions since ([record](d6-coverage.md)).
- The limits of section 7.2 were not compared by a tool, see [above](#the-limits-of-performance).
- LIM-06 asked to enable the block within the new TRFC also after a smaller one. By 5.1#8 that cannot happen. The maintainer has decided the row, and the test does what it says: with TRFC from 64 to 1023 the enable came 76 clocks after the last REFRESH and the first ACTIVATE after 92. From 1023 to 64 these are 1,036 and 1,052 clocks.

## Not confirmed

| What | How to check it |
| --- | --- |
| The new tests on Linux | CI, once the item table names them |
| The unit test that asks for a test at the item of each patch. It fails for the 15 patches of AXI-04, AXI-07, AXI-08, AXI-10, AXI-11, BAD-02, CMD-02, ORD-03, ORD-04, PHY-02, PHY-04, PHY-05, REF-03, REF-06 and RND-01 | `python3 -m unittest discover -s tests` after the rows are entered |
| The processor time of the tests of the second table without other load. The two random tests were to stay under about 60 s, and here they took more | A run on a machine at rest |
| Goals that fail only rarely. Five seeds do not show them | The nightly regression with new seeds |
| The first and the last legal value of each limit in `t_any_limits`. The test writes them, and the goal does not read them at the registers | A look at the writes of TIM0 to TIM3 and LAT in the log |
