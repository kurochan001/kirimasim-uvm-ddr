# D4: the models of the PHY and of the DRAM

[日本語](d4-model.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-28 · Written from the specification by a session that has seen neither the RTL nor `ddr_rules`. Codex has reviewed it at `9a7bab7` and looked at the corrections six times. The last look, at `90af20b`, covered the changes [after the sixth look](#after-the-sixth-look) and found nothing new in the models. No point about them is open.

Checked with: kirimasim 0.7.4.

## The parts

| File | What it does |
| --- | --- |
| [ddr_phy.sv](../../tb/ddr/ddr_phy.sv) | Turns the four slots of a cycle into pins, makes CK, takes read data with the strobes of the DRAM, and returns each line after 1 to 16 cycles |
| [ddr_dram.sv](../../tb/ddr/ddr_dram.sv) | One DDR4 SDRAM at the pins. It obeys the mode registers that it gets there, keeps its content in pages, and reports what it cannot make sense of |
| [tb_ddr_dram.sv](../../tests/sims/ddr/tb_ddr_dram.sv) | Drives the pins of the DRAM alone |
| [tb_ddr_phy.sv](../../tests/sims/ddr/tb_ddr_phy.sv) | Stands in the place of the controller, with both models behind the PHY interface |
| [sims_ddr_model.py](../../tests/sims/sims_ddr_model.py) | Registers the six simulations |

## How to connect them

```systemverilog
dfi_if   dfi (.clk(clk), .rst_n(rst_n));       // the block drives it, and gets phy_rddata back
ddr4_if  pins ();
ddr_phy  #(.DELAY_MIN(2), .DELAY_MAX(2)) phy  (.dfi(dfi), .pins(pins));
ddr_dram #(.ROW_BITS(16))                dram (.pins(pins));
```

The order of the files is `ddr_pkg.sv`, `ddr4_if.sv`, `dfi_if.sv`, `ddr_phy.sv`, `ddr_dram.sv`. The parameters are the first values of variables, which a test may change while it runs:

| Setting | Meaning |
| --- | --- |
| `phy.delay_min`, `phy.delay_max` | Cycles from the last read slot of a line to its return, 1 to 16. Two different values give each line a random delay, and the order stays |
| `dram.row_bits` | 14, 15 or 16, as MAP.ROWS says. Change it while RESET_n is 0 |
| `dram.attached` | 1: the DRAM is at the pins, as always before a bench changes it. 0: [no DRAM is there](#a-bench-without-the-dram) |

What a bench may ask the DRAM:

| Name | Answer | Serves |
| --- | --- | --- |
| `read_byte`, `write_byte` | One byte by bank group, bank, row, column and half of the column | PHY-02, scoreboard |
| `read_line`, `write_line` | The 8 columns of a line, 16 bytes | PHY-02, MAP-01, scoreboard |
| `seen[command]` | Commands since the last RESET_n, by `ddr_pkg::command_e` | ORD-01 |
| `mode`, `mode_set`, `cl`, `cwl`, `al`, `wr`, `tccd_l`, `burst`, `dm_on` | The mode registers, and what they mean | INIT-01 to INIT-05 |
| `busy()` | Data of a READ or a WRITE is still to come | The end of a test |
| `reports` | The number of reports, which the PHY has too | INIT-04 |

A class cannot name an instance, so a UVM bench needs a small class in the top module that calls these functions. A trial with an abstract class in a package and its child in the module ran.

### A bench without the DRAM

The item SW-01 wants all 12 changes between the four values of `PINS.RESET_N` and `PINS.CKE` (5.2#1). A DRAM forbids three of them, and the model reports these with `DRAM_CKE`: both rise together, RESET_n rises while CKE is 1, and CKE falls while RESET_n is 1. For such a test the bench takes the DRAM off the pins:

```systemverilog
dram.attached = 1'b0;                          // from here on nobody listens at the pins
// the changes of PINS, and whatever else a DRAM would report
dram.attached = 1'b1;                          // a power-up, best with RESET_n and CKE at 0
// the whole start of section 5.3, with the wait of its step 1
```

- At 0 the model reports nothing and drives nothing, also in the middle of a READ. It keeps no state: the commands in `seen`, the mode registers and the content are gone, and `write_line` and `write_byte` have no effect.
- The change to 1 is a power-up. The content is unknown, no mode register is set, and RESET_n has to be 0 before it is 1. If RESET_n is 1 at this moment, `DRAM_START` comes at once, and `DRAM_CKE` too unless CKE is 0.
- There is no way to turn off a single rule with it. A DRAM that has been away answers no READ before a whole start, and this begins with RESET_n at 0 while the DRAM is there.
- `reports` counts on, so a report from before does not get lost, and `row_bits` keeps its value.
- Leave it at 0 for some time, and change it away from the edges of CK. If it goes to 0 and back at one moment, it depends on the simulator whether the model sees that. kirimasim 0.7.4 does, and the model then begins with a power-up.

The switch belongs to the model of the DRAM alone. The model of the PHY has no report about the values of phy_reset_n and phy_cke, except `PHY_PIN` for X and Z and `PHY_LATE` for a late change. In a trial with all 12 changes it reported nothing, with the DRAM and without it. A READ without the DRAM brings `PHY_STROBE`, because no strobe comes back. The checker and the monitors at the same pins do not know the switch.

`ddr_dram_reports` has seven parts for it. The same sequence, with the 12 changes, a start, a WRITE, a READ and five wrong commands, brings 8 reports with the DRAM, none without it, and 8 again after its return. The other parts bring it back while RESET_n is 1, without a start and with one that lacks the reset alone, and while RESET_n is 0, with a whole start and with one that has no MRS.

## The reports

Each report is an `$error` whose text begins with a label.

| Label | When |
| --- | --- |
| `DRAM_MRS` | A mode register is left out, comes too early, or does not exist |
| `DRAM_START` | An access before the start is complete, no ZQCL, or no RESET_n at 0 |
| `DRAM_CKE` | CKE is 1 when RESET_n rises, CKE falls, a command stands at the edge at which CKE rises or while it is 0 |
| `DRAM_MODE` | A setting that the model does not have, or a start in which no MR0 resets the DLL |
| `DRAM_CMD` | A code outside the table of section 2.4, such as ZQCL with bit 10 at 0 |
| `DRAM_BANK` | A command to a bank in the wrong state |
| `DRAM_ADDR` | A row with too many bits, or a column in the middle of a line |
| `DRAM_PIN` | X or Z on RESET_n, CKE, CS_n or a pin of a command |
| `DRAM_DATA` | A WRITE without all its strobes, or with unknown data or mask |
| `PHY_STROBE` | No strobe from the DRAM while phy_rddata_en was 1 |
| `PHY_SLOTS` | phy_rddata_en was 1 for a number of slots that makes no whole line |
| `PHY_PIN` | X or Z on phy_reset_n, phy_cke, phy_cs_n or an enable |
| `PHY_LATE` | The interface changed in the middle or in the second half of a cycle, also if it changed back at a later time. The report comes at the next edge of clk, once for the cycle |
| `PHY_CLOCK`, `PHY_SETTING` | The period of clk changed, or a delay is out of range |

A wrong latency shows as wrong data and, at the ends of a row of bursts, as `PHY_STROBE` or `DRAM_DATA`. The models check no limit of time: that includes the waits of the start, the time that CK has to be stable, and the number of refreshes. Content does not fade without refresh.

## Choices

- Unwritten bytes are X. Section 9.1 excepts exactly these bytes from being known, and X equals no value that somebody has written, so a comparison with `===` finds them.
- The DRAM answers a READ only after all seven mode registers, the reset of the DLL and ZQCL. Before that READ and WRITE have no effect. After a wrong order alone it works.
- X comes on DQ, with strobes, where the model cannot know: a closed bank, a bank with two ACTIVATEs, a line whose WRITE is still under way, two lines at one time.
- The model also has what it needs to obey the registers beyond section 5.3: bursts of 4, the choice by A12, additive latency, the mask off, the outputs off. Everything else that changes what happens at the pins is a `DRAM_MODE`. Electrical settings, such as the termination, have no effect and no report.
- A mode register may be written again, and its last value holds. The order counts for the first writes, and one write of MR0 has to reset the DLL. A setting that the model does not have is reported when it is written, also when a later write takes it back. After that write the model works.
- The PHY reads the interface in the middle of a cycle. A line could not go back after one cycle otherwise, because its last data is then still in the DRAM. It takes what stood there before this moment. So the outputs of the block have to be stable from the middle on, and the PHY watches them until the next edge of clk. It leaves out what means nothing: the other signals of a slot without a command, the data and mask of a slot without write data, and with a command the bits that the table of section 2.4 does not specify, as long as they are 0 or 1. In a cycle that begins with a reset it does not look at the interface.
- CK rises for a slot 3 DRAM clocks after the slot begins. Commands, write data, RESET_n and CKE have this same delay.
- All edges of the pins are counted from the last edge of clk, so rounding to 1 ps does not add up.
- Without a line phy_rddata is X. Outside write data DM_n is 1.
- The PHY takes read data in the slots with phy_rddata_en alone. A PHY that waits for the first strobe would hide a wrong read latency.

## What was run

On macOS arm64, on a machine with much other work, so the CPU time counts and not the elapsed time.

| Simulation | Content | Result |
| --- | --- | --- |
| `ddr_dram` | All 128 pairs of CL 9 to 24 and the 8 values of CWL, each address bit, masks, the back door, bursts of 4, 24 starts that write each mode register twice, resets | Pass, 346,911 checks |
| `ddr_dram_2400` | The same with a clock of 0.833 ns | Pass, 346,659 checks |
| `ddr_dram_reports` | 107 parts, nearly all with one mistake each, and the switch `attached`. Once with a clock of 1.25 ns, and once with one of 0.833 ns that begins after 9000 s | Pass: the announced labels alone, and in the right number. 184,653 checks each |
| `ddr_phy` | All 90 pairs with CWL up to CL and 50 bursts for each, the delays 1, 2, 7, 16 and a changing one, 40 resets with traffic under way, 5 at a chosen phase, the places of the bytes, and outputs that move within a cycle | Pass, 1,910,286 checks, 3,040 lines |
| `ddr_phy_2400` | The same with clk at 3.332 ns, and 20 pairs at 3.333 ns, where a DRAM clock is no whole number of ps | Pass, 2,172,495 and 802,220 checks |
| `ddr_phy_reports` | 124 parts, each with clk at 5 ns, 3.332 ns and 3.333 ns, and at 3.333 ns once more with a clock that begins after 4500 s. Two of the four runs begin with an edge of clk at time 0: a controller with wrong latencies, without a mask, without a mode register, and a wrong interface | Pass, 1,142,053, 1,223,967, 1,223,879 and 1,224,099 checks |

`ddr_phy` took about 6 s of CPU time and 21 MB before the review, and has not been measured since.

The latency test of D4 is a part of `ddr_phy_reports`. For CL 10 to 23, with CWL values from 9 to 18, the controller is one clock too long and one clock too short, first in CL and then in CWL. In each of these 56 cases at each speed all 24 lines came back wrong. With a wrong CWL none was stored right, and with a wrong CL all were. With the right latencies all were right.

Four more seeds of `ddr_dram`, `ddr_phy` and `ddr_phy_2400` each had no error. Two runs of `ddr_dram` and of a shorter `ddr_phy` with `--race-seed` had none either. After each round of corrections one more seed of `ddr_phy` at 5 ns, at 3.332 and at 3.333 ns and two runs with `--race-seed` had no error, and one more seed of `ddr_phy_reports` gave the announced reports alone. After the second and the third look four runs of it with `--race-seed`, two at 5 ns and two at 3.332 ns, did so too, and after the fourth look three, one at each clock. With the switch of the DRAM two more seeds of `ddr_dram_reports`, one of them at 0.833 ns, three runs of it with `--race-seed` and one of `ddr_dram` had no error of the bench. After the fourth look two more seeds of `ddr_dram_reports` and two runs with `--race-seed`, one of each at 0.833 ns, and one more seed and one run with `--race-seed` of `ddr_dram` had none either. The same holds for `ddr_phy` and `ddr_phy_reports` at 3.333 ns with the first edge of clk after 2 s. After the fifth look `ddr_phy_reports` also ran with both beginnings of clk at each of the three clocks, and after 1.1 s and 4500 s, besides more seeds and runs with `--race-seed` as before. None had an error of the bench. After the sixth look, which changed the DRAM alone, eight runs of the bench of the DRAM and four of the bench of the PHY with other seeds or `--race-seed`, three of them after 9000 s, had none either.

## Planted bugs

`python3 scripts/mutate.py --out work/<new directory>` finds all 39: 21 in the PHY and 18 in the DRAM. Six of them came with the [corrections](#after-the-review), three with the [answers](#the-answers-to-q-35-to-q-37), two after the [second look](#after-the-second-look), and two with the [switch](#a-bench-without-the-dram): `dram_back_with_state` comes back with its old state, and `dram_back_after_reset` misses that RESET_n was not at 0 since the return. Three came [after the third look](#after-the-third-look), three [after the fourth](#after-the-fourth-look), two [after the fifth](#after-the-fifth-look), and the last two [after the sixth](#after-the-sixth-look). The unit test of the mutants wanted each block in `docs/strategy/blocks.toml`, which lists the design alone. It now also takes `tb/ddr/<block>.sv`.

## Answers to the questions

The maintainer answered the four questions of this record on 2026-12-28, each in the way in which the models had read the text.

| Clause | Answer | In the models |
| --- | --- | --- |
| 2.4#3 | phy_reset_n and phy_cke take the same delay as commands and write data, with phase 0 of their cycle | No change |
| 9.1#2 | Slots on their way are dropped at a reset of the block, and the pins take the values of section 3 at once | No change |
| 2.4, 9.3#2 | The outputs of the PHY interface have their values at the latest in the middle of the cycle, and the PHY may use them from there on | No change |
| 5.3#7 | Before step 6 software may write a mode register again. The first writes keep the order of the table, TMRD and TMOD hold after each write, TDLLK counts from the last write to MR0 that resets the DLL, and the last value holds | Corrected in two places, see below |

A second write already changed CL and CWL. Two other cases were wrong: the model reported an MR0 without the reset of the DLL at once, although a second one could still bring it, and a setting that it does not have kept it silent after a second write had taken the setting back. `ddr_dram` now writes each register twice in 24 starts, and the model of before fails there. The waits of this answer are the work of `ddr_rules`.

## After the review

Codex reviewed the models at `9a7bab7` and left its findings about them in a file, which this session was given on 2026-12-28. The session checked each point against the specification.

| Point | Clause | What the session found | What changed |
| --- | --- | --- | --- |
| A command at the edge of CK that falls on the edge of clk with rst_n at 0 | 3#2, 9.1#2, Q-25 | The PHY already dropped it, with all slots in flight. No test looked at the edge itself: the bench compared the pins 1 ps later | The model did not change. `ddr_phy` sends an ACTIVATE in each phase, and in all four, before a reset. It counts what a device accepts at each edge of CK. Only phase 0 arrives |
| Where the bytes lie | 2.4#16 to 2.4#23 | The place was right. The bench compared the back door with its own content, but no value came by hand, and nobody looked at the lines beside | The model did not change. `ddr_phy` writes a line with values by hand: all bytes, some bytes on both lanes and both edges of the strobes, and none, and then the line in the other bank group. Seven places beside it have other bytes and have to keep them |
| Stability of the interface | 2.4#4, 2.4#5, 2.4#22 | A gap. The PHY compared the interface once, at 15/16 of the cycle. It missed each pulse that was over by then, and each change after it | The PHY watches the interface from its reading to the next edge of clk. `ddr_phy_reports` puts pulses on each of the 11 outputs in the second half. The model of before missed all of the first 44 at both speeds, and now each has its one report |

The third point led to one more gap in the bench. Its outputs changed at the edge of clk alone, so a PHY that reads too early passed. In one cycle of four of `ddr_phy` the outputs are now wrong for a part of the first half. In another one of four the signals that mean nothing change in the second half.

The six new planted bugs, and the simulation that finds each:

| Planted bug | What it does | Found by |
| --- | --- | --- |
| `phy_reset_after_ck` | CK rises first at the edge that takes the reset, and the command leaves the pins only after it, at the same time | `ddr_phy` |
| `phy_reads_early` | The PHY reads the interface at 5/16 of the cycle | `ddr_phy` |
| `phy_late_pulse` | A late change that is taken back is forgotten | `ddr_phy_reports` |
| `phy_late_window` | The PHY stops watching at 15/16 of the cycle | `ddr_phy_reports` |
| `phy_late_unused` | A late change of the address counts without a command | `ddr_phy` |
| `dram_groups_swapped` | Each command goes to the other bank group | `ddr_phy` |

The bench of before passes with `phy_reset_after_ck` and with `phy_reads_early`. It finds `dram_groups_swapped` through the back door. The three about late changes were not tried with it.

The review also compared the codes of CL 9 to 24 and of the eight values of CWL with a public copy of document [2], section 1.5, and found them the same. The original was not available to it, and this session has not compared them itself. It names as not checked: the combinations with the speed of the device, the bits of `FOREIGN`, and the electrical timing. It ran the test of the places after the full waits of 200 and 500 us. The bench cuts them short, and the models check no time.

The three questions that this session had after the review are [answered](#the-answers-to-q-35-to-q-37).

What the session saw for these corrections, beyond the [list](#what-this-session-has-seen) below:

- The file with the findings, the changed specification, and the questions Q-11 to Q-25. A search in the file of the questions also showed the beginnings of Q-09, Q-10 and A-01.
- Some of these questions say in passing how the RTL works: that it keeps what is left of each limit (Q-11), how soon and in which order it sends a REFRESH (Q-14, Q-18, Q-19), and when its refresh debt stops (Q-20). Others say what `ddr_rules` does or leaves out (Q-11, Q-17, Q-20 to Q-23). None of the three points is about these things.
- With the request came a newer `HANDOFF.md`, and the state of git in the original repository: names of changed files of the RTL and its benches, and first lines of commits. The session listed the names of the planted bugs on `main`, which hint at faults of the RTL. It opened none of these files.
- From the original repository it took eight files by name: the text of the specification in two forms, its two Word files, the questions in both languages, and `scripts/mutate.py` with its test. It fetched no history.

## The answers to Q-35 to Q-37

The answers came on 2026-12-28, each as recommended. They are about the PHY interface, which `ddr_dram` does not see, so `ddr_dram` has not changed. The session tried the PHY of `f166869` first. It kept to none of the three in full.

| ID | Answer | What the PHY of before did | Now |
| --- | --- | --- | --- |
| Q-35, 2.4#4, 2.4#22 | An output without a meaning in a slot need not be stable | It left out a slot without a command or without write data. It reported a late change of the bits that the table of section 2.4 does not specify for PRECHARGE, REFRESH and ZQCL | These bits are left out too, as long as they are 0 or 1 |
| Q-36, 2.4#4 | A change exactly in the middle of the cycle is not in time | It reported the change only when it had read the interface before it in this moment. Otherwise it took the new value without a word | It takes the value from before the middle and reports the change, in both orders of the processes |
| Q-37, 2.4#4 | A change that is undone in the same moment of the simulation is none | It reported a change that was undone after one or more rounds of nonblocking assignments. In the middle it could take the value in between and send a command that nobody gave | It judges a moment by what it leaves behind |

The answer to Q-36 allows a report that depends on the order of the processes. In this model it does not. The bench makes each change once planned before the reading of the PHY and once after it, and counts that both orders came up. Two runs with `--race-seed` gave the same result.

The tests are in `ddr_phy_reports`, at 5 ns and at 3.332 ns:

- For Q-35, pulses on the signals of a slot to which they mean nothing, and on six bits in the slots of PRECHARGE for one and for all banks, REFRESH and ZQCL. The bits that these commands specify are reported.
- For Q-36, a change of each of the 11 outputs in the middle, in both orders. Each has one report, and the pins show the value from before.
- For Q-37, changes of each output that are undone at once or after one to three rounds, in the first half, in the middle in both orders, and twice in the second half. None is reported, and none reaches the pins.

`ddr_phy` has two of them in its random traffic too: signals without a meaning change from the middle on, and in one cycle of eight every output changes and changes back in one moment. Its outputs also get their values as late as 1 ps before the middle.

| Planted bug | What it does | Found by |
| --- | --- | --- |
| `phy_late_open_bits` | A late change counts in the bits that REFRESH leaves open | `ddr_phy_reports` |
| `phy_middle_in_time` | A change in the middle passes when it comes before the reading | `ddr_phy_reports` |
| `phy_width_ignored` | A late change counts also when it is undone in the same moment | `ddr_phy_reports` |

For this the session read the three rows of the questions, and searched the specification on `main` for changes in the sections 2.4, 3, 5.3, 5.4, 9.1 and 9.3. There were none. It took `mutate.py`, `verdict.py`, `harness.py` and two unit tests from `main`. The row Q-35 says in passing that registers drive all these outputs in the RTL. With the request a newer `HANDOFF.md` came again without being asked for. It names a second fault of the RTL, a `TFAW` that did not hold over a quick disable and enable, and the numbers of its planted bugs.

## After the second look

Codex looked at the corrections, and its part about the models came to this session on 2026-12-28. It found the three points of Q-35 to Q-37 settled for what it tried, named no new fault, and listed cases to keep. The session went through them:

| Case to keep | Clause | Where it is tested |
| --- | --- | --- |
| Known bits in a command, apart from the stability | 2.4#5 | A gap, see below |
| Changes 1 ps before, in and 1 ps after the middle | 2.4#4 | `ddr_phy` has outputs that settle 1 ps before the middle, `ddr_phy_reports` the other two, now also as pulses of 1 ps |
| Pulses of 1 ps at 54% of the cycle and 2 ps before its end | 2.4#4 | New in `ddr_phy_reports`, for each of the 11 outputs |
| A pulse that is undone in the same moment | 2.4#4 | `ddr_phy_reports` and `ddr_phy` |
| A reset after an ACTIVATE in each phase, counted at the edge | 3#2, 9.1#2 | `ddr_phy`, both speeds |
| The bytes at their places, and the lines beside, without a READ | 2.4#16 to 2.4#23 | `ddr_phy`, both speeds |
| Signals without a meaning do not count | 2.4#5, 2.4#22 | `ddr_phy` and `ddr_phy_reports` |

The first case showed a gap that the correction for Q-35 had made. The PHY left out the open bits of PRECHARGE, REFRESH and ZQCL altogether, so it was silent when such a bit became X or Z late. The PHY of before the answers had reported this. Section 2.4#5 wants every bit of a command to be 0 or 1, also an open one, and Q-35 is about stability alone. Now a late change between 0 and 1 passes and one to X or Z is a `PHY_LATE`. An open bit that is unknown in the middle already goes to the pins, where the DRAM reports it.

`ddr_phy_reports` tries each of the 11 open bits of the four commands with X and with Z, until the end of the cycle and only for a time. The PHY of `ed6b9b2` reported none of the 44. Two planted bugs came with this: `phy_late_unknown` hides the unknown bits of REFRESH again, and `phy_short_pulse` takes a pulse of 1 ps for one without a width. `ddr_phy_reports` finds both.

For this the session read the part of the second look that is about the models, and took `verdict.py` and its test from `main`.

## After the third look

Codex looked at the change of the second look and got the expected results from the PHY. It found one gap in the bench, and the part about the models came to this session on 2026-12-28. The gap is real. When the session closed it, it found a fault of the PHY model by itself.

### Every single bit

The 44 trials with unknown bits took one or two bits for each signal, so a fault in another single bit could hide. The example of the review was bit 0 of the address of REFRESH. This holds for the clauses 2.4#5 and 2.4#7 to 2.4#15, and for more than the open bits: the bench had late changes of one bit of the data and of the mask alone. `ddr_phy_reports` now changes every single bit of a slot in each of the four phases, one at a time, at 65% of the cycle and for 1 ps: to the other known value, to X and to Z.

| Bits | Changes | Expected |
| --- | --- | --- |
| The open bits of a command: 13 for PRECHARGE of one bank, 16 of all banks, 17 for REFRESH, 16 for ZQCL | 744 | A report for X and Z, which are 496, and none for the known value |
| The bits that the table specifies, for all eight commands | 1,272 | A report for each |
| Write data and mask in a slot with write data, phy_cs_n, the two enables, phy_reset_n and phy_cke | 492 | A report for each |
| The bits of a command, of write data and of the mask in a slot without either | 684 | None |

What the table specifies is written in the bench by hand and not taken from the model. No change may bring a report of the DRAM, since none reaches the pins. The model gave what was expected for all 3,192 changes at each of the three clocks.

Two planted bugs came with this. `phy_open_a0` is the example of the review, and `phy_late_one_byte` leaves out the lowest byte of the write data. The bench of before passes with both at 5 ns. Now 8 changes find the first one there, and 96 the second. The earlier tests of the open bits stay, with unknown values that last to the end of the cycle or stand in the middle.

### The middle of a cycle of 3.333 ns

The review ran its trials at 3.333 ns too, where `ddr_phy_reports` had never run. The new parts passed there and older ones did not. The middle of such a cycle is at 1666.5 ps, and the simulation has whole ps. The PHY rounded each time from the edge of clk by itself, and an error of the floating point decided about the half: in 6,112 of 20,003 cycles it read the interface at 1666 ps, and in the others at 1667.

By 2.4#4 an output may still change at 1666 ps, before the middle. The PHY then reported it as late in about a third of the cycles, and could take the old value and send a wrong command. This was a fault of the model, and only with a period of an odd number of ps. Outputs that change at the edge of clk, as those of a design without delays do, never met it.

Now half a ps is rounded up, so the PHY reads at 1667 ps in every cycle. The bench had the same doubt, since it took 1666 for the middle, and it now counts 1667 as the first ps after it. `ddr_phy_2400` settles outputs in the last ps before the middle at 3.333 ns too, `ddr_phy_reports` has a part for this, and it runs at 3.333 ns as well. Both failed with the PHY of before. The planted bug `phy_middle_early` takes the correction back.

### What the session read for this

It read the part of the third look that is about the models. From `main` it took the scripts that judge the planted bugs, their tests and the specification, which has four new clauses, 5.6#9, 5.8#11, 5.9#8 and 5.10#10. None is about the models. A newer `HANDOFF.md` and the first lines of five commits came into its context without a request. They name a second fault of the design, TFAW over a quick disable and enable, the numbers of planted bugs and formal results, and tests of the scoreboard. The session saw the names of planted bugs of the scoreboard when it compared its files with `main` by name. It opened none of them.

## After the fourth look

Codex confirmed the correction for the single bits and the parts of the switch, and reproduced two more faults of the models. The part about the models came to this session on 2026-12-28. Both hold.

| Point | Clause | What was wrong | What changed |
| --- | --- | --- | --- |
| A start without a reset | 5.3#2, 5.3#4, 5.3#5 | The start begins with RESET_n at 0. A DRAM that came back to the pins while RESET_n was 1 reported this, and then answered after the rest of the start. This record said that it would not | READ and WRITE have no effect until RESET_n has been 0 while the DRAM was there, and the first of them is a second `DRAM_START` |
| The middle of a cycle late in a simulation | 2.4#4 | A real number of ns has less room behind the point the later it is. With the first edge of clk after 1.1 s, the small number that rounded half a ps up got lost: with a cycle of 3333 ps the PHY read at 1666 ps in 10,081 of 20,003 cycles, before the middle | The PHY counts in whole ps, from step to step of a cycle. In a trial it read at 1667 ps in all 20,003 cycles, with the first edge at once, after 1.1 s and after 2 s |

The first fault did not need the switch. It was there at the first power-up too, and after RESET_n at X, when nobody can say whether there was a reset. Now RESET_n at X makes a new reset due: a change from X to 1 is reported with `DRAM_START`, and the content was unknown already.

`ddr_dram_reports` has two new parts, a whole start after a power-up without RESET_n at 0, and one after a return while RESET_n is 1. In the second one RESET_n was at 0 while the DRAM was away. The part with RESET_n at X now goes on with a start too. In all three the storage stays X and the pins stay free. A return with RESET_n at 0 and a whole start already had a part, which writes a line and reads it back. `ddr_phy_reports` has a run whose clk begins after 1.1 s. The time in which nothing happens costs next to nothing. The limit of time of `simulate` in `harness.py` is an argument for this, 1 ms as before when a simulation does not name one.

The models of before fail in these parts, the PHY in 115 places. With an early clk the PHY of before still passes. Three planted bugs came with this: `dram_no_reset_needed`, `dram_x_is_a_reset` and `phy_real_time`, which counts in real numbers again. `phy_middle_early` now reads too early in every cycle, since no error decides about it any more.

For this the session read the part of the fourth look that is about the models. Its copy was already as `main` in the files that it shares.

## After the fifth look

Codex found the two faults of the fourth look corrected, and reproduced two more in the way the PHY keeps its time. The part about the models came to this session on 2026-12-28. Both hold.

| Point | Clause | What was wrong | What changed |
| --- | --- | --- | --- |
| An edge of clk at time 0 | 2.4#3, 3#1, 3#2 | Two edges of clk show the PHY its period, and one edge with rst_n at 0 is a reset. The PHY kept 0 for an edge that has not been yet. So an edge at time 0 did not count, and if it took the reset, the first cycle at work had no CK, no new value at the pins and no `PHY_LATE` | Time 0 counts as any other time, and -1 says that there was no edge yet |
| The time very late in a simulation | 2.4#4 | The steps were whole ps, but the time of an edge still came from a real number of ns. After 4500 s this number misses some times by 1 ps, so the period was wrong in some cycles, and the PHY read too early again | The unit of time of the PHY is 1 ps, and it takes the time as a whole number. No real number is left in it |

Nobody will simulate this block for 4500 s. The point is that the result does not depend on the time any more, so that there is no first time at which it goes wrong.

The bench could not see the first fault. It gave three edges of clk before the first reset, and it kept 0 for no edge itself. `ddr_phy_reports` now begins with a reset at the first edge of clk. The cycle after it needs four periods of CK, the new phy_reset_n at the pin, and a `PHY_LATE` for a pulse of 1 ps in its second half. Two of the runs begin with the rising edge at time 0, the others with half a cycle before it. The simulations `ddr_phy` and `ddr_phy_2400` keep their three edges before the first reset. The late run now begins after 4500 s in the place of 1.1 s, and the bench counts in whole ps too. With the PHY of before the runs from time 0 show 8 faults and the late one 493, and the others none.

Two planted bugs came with this: `phy_edge_at_zero` and `phy_time_from_ns` take the two corrections back. `phy_real_time` stays, and only the late run finds it. In a trial of 20,003 cycles it read too early in 4,641 after 1.1 s and in 19,843 after 4500 s, so the later beginning is the stricter one. The model read at 1667 ps in all of them, also from time 0 and after 2 s.

The model of the DRAM keeps one time, at which a strobe has lost its level, as a real number of ns with 0 for none. It is only compared with the present time for being the same, and no strobe has a level at time 0, so the session left it. That was [wrong](#after-the-sixth-look).

For this the session read the part of the fifth look that is about the models. A newer `HANDOFF.md` came into its context without a request. It says how far D5 is, and that Codex found no open point in D2 and D3. Its copy was already as `main` in the files that it shares.

## After the sixth look

Codex found the two corrections of the fifth look right, and one fault more, in the model of the DRAM. The part about the models came to this session on 2026-12-28. The point holds.

By 2.4#20 the first transfer of a slot belongs to the rising edge of DQS and the second one to the falling edge, and each byte to a pair of its own. An edge goes from one level to the other at one time. A pair that has no level before it gives no edge, so the byte of this edge is lost, and the model reports `DRAM_DATA`. To tell the two cases apart the model compares two times. They were real numbers of ns, and after 8796 s such a number has steps of about 2 ps. A pair without a level for 1 ps could then pass as a clean edge, and the byte was stored without a report. The record of the fifth look had seen this comparison and called it harmless, which it was not.

The unit of time of the DRAM is now 1 ps as well, the time is a whole number, and -1 says that no level was lost. With this neither of the two models has a real number for a time.

The bench had tried a WRITE without any strobe for one half, but never a gap before a single edge. A new part of `ddr_dram_reports` takes the level of one pair away for 1 or 2 ps before one edge, with Z and with X, for each of the 8 edges and both pairs. In each of the 64 WRITEs one byte is lost and reported, and the 15 others are right. The simulation has a second run for the late time, with the clock of 0.833 ns, which begins after 9000 s. The model of before passes the new part in the first run and fails 37 checks in the second one.

Two planted bugs came with this. `dram_time_from_ns` compares real numbers of ns again, and only the late run finds it. `dram_gap_ignored` takes each edge for a good one.

The bench of the PHY has no such gap in the strobes of the DRAM, because the model of the DRAM makes none. Codex tried 396 READs with an independent bench, and the PHY told a gap of 1 ps from a clean edge in all of them. This session has not repeated that.

For this the session read the part of the sixth look that is about the models, and took `mutate.py` and its test from `main`. The script now refuses a patch whose surrounding lines have changed. All 39 patches fit.

## What this session has seen

This section is as it was before the review.

The maintainer accepts D4 as the work of separate sessions on the condition that this is recorded. The list comes from the conversation as the session still has it. The session wrote it about itself, and nobody has compared it with a log.

What the start-up context showed without a request:

- The user's own instructions, about a proxy for shell commands, and `CLAUDE.md`, `AGENTS.md` and `HANDOFF.md` of the original repository.
- The state of git in the original repository: the branch, the untracked directory `tb/ddr/`, and the first lines of five commits about the review of D2. Two of them say something about its content: that formal properties now aim at the outputs and the payload, and that benches find the faults that the review names.
- Lists of tools and skills. A tool for memory was among them. No content of a memory was shown, and the session asked for none.

About the RTL, this context had the summary of D2 in `HANDOFF.md`: 12 files, 10 formal targets with a planted bug for each block that has one, the names of the simulations, and that every limit of section 7.2 holds. It had no code, no signal, no state and no timing of the RTL. A newer `HANDOFF.md` came with the request for this addition, when the models were already on `main`. It adds one fault that could keep read bursts waiting for ever, 17 weak checks, and the number of the planted bugs. The correction of the mode registers above was made after it.

What the session opened in its copy:

| Group | Files |
| --- | --- |
| Specification and plan | `vplan/spec.txt` in full, `docs/ddr/PLAN.md` in full, the rows of `vplan/ddr_mc_items.sheets.toml` about PHY, INIT, MAP and ORD |
| Shared parts | `ddr_pkg.sv`, `ddr4_if.sv` and `dfi_if.sv` in `tb/ddr/` |
| Notes | `d0-trials.md` in full, and the beginnings of `d0-trials.ja.md`, `tool-gaps.md`, `d1-sources.md`, `d1-sources.ja.md` and `m9-second-design.md` |
| Style | Parts of `tb/agents/axi4_mem/axi4_if.sv` and `tests/sims/agents/tb_axi4_mem.sv` |
| Scripts and tests | `harness.py`, `run.py`, `sims_common.py` and `sims_ddr_mc.py` in `tests/sims/`, `scripts/mutate.py`, and parts of `tests/test_sims.py`, `tests/test_mutate.py` and `tools/local_ci.py`. A search for tool calls showed single lines of `scripts/assess.py`, `scripts/dv.py`, `scripts/toolchain.py` and the unit tests |
| Lists and settings | `docs/strategy/blocks.toml`, `.gitignore`, the head of `tb/sim.toml`, single lines of the two `docs/README` files and of `README.md`, the names of files in several directories |

- `project.toml` was asked for too, but the output ended before it.
- The copy has no RTL of the controller. In `rtl/` it has a FIFO and the generated registers, whose names the session listed and whose content it did not open. The checks of the repository read them.
- The sources of the trials of D0 are not in the copy. The record of the trials says how their PHY and DRAM worked in outline, and that their session had read the RTL that LiteDRAM generates. From this record comes the form of the pages, one packed vector for each row.
- The plan names the blocks of the RTL with their roles, and the check `items` printed names of blocks from the plan workbook. The revision history of the specification says that two definitions came after the review of the RTL.

Outside the copy:

- The session opened the file with the working rules for the two sessions of D4, and the saved output of its own commands.
- It ran kirimasim 0.7.4 and the Python environment of the original repository, both named by `env.sh`, and the tools of the system, such as git and patch. The scripts of the repository started kirimasim-regress. Whether they started another tool from the same directory was not followed, nor whether the proxy of the user's instructions stood between the session and its commands.
- It opened no other file of the original repository, nothing of the session that writes `ddr_rules`, nothing on the web, and no source of another controller, model or checker. It started no other agent.

What the session cannot be sure of:

- What the language model learnt before. Its general knowledge of DDR4 comes from there, and public controllers and models of a DRAM can be a part of it. The session copied none knowingly, and cannot rule out an influence.
- Whether a misreading is independent. The item table names the same language model, `claude-opus-5-6`, as the author of its drafts. Sessions of one model can misread a text in the same way without seeing each other's work.

## Not confirmed

| What | How to check it |
| --- | --- |
| From general knowledge, not compared with a document: the codes of the write recovery but for 12 and 18, and of TCCD_L but for 5 and 6 | Compare `wr_of` and the case of MR6 in `ddr_dram.sv` with section 1.5 of document [2] of the [sources](d1-sources.md) |
| The codes of CL and CWL. They come from general knowledge, and the review found them the same in a public copy of [2] | Compare `cl_of` and `cwl_of` with the original. Both benches have the codes a second time |
| Which values of CL and CWL a device allows at its speed. The model takes every pair | The tables of the speed bins in the data sheet of the device |
| From general knowledge too: the bits of `FOREIGN` in `ddr_dram.sv`, and the places of the burst length, the additive latency and the switch for the outputs | The same section. The values of section 5.3 use none of them but the burst length 0 |
| From general knowledge too: the preamble of the strobes at 0 for one clock, half a clock at 0 after the data, read strobes at the edges of the data and write strobes in its middle | The timing figures for READ and WRITE in [2] |
| The models with the RTL, and with `ddr_rules` at the pins | D5 |
| A gap in the strobes of a READ. The PHY takes no edge after one, and no test of this session tries it | A bench that plays the DRAM, as the one of the sixth look did |
| A DRAM whose strobes do not stand exactly at the edges of CK. By its construction the PHY takes strobes that are late by less than a quarter of a clock, and nothing has tried it | D7, or a delay in the strobes of `ddr_dram` |
| What `--race-check=3` of kirimasim says: one warning for each bench, about the order in which two processes wake at time 0. The runs passed, and nobody has followed it up | Read the guide of kirimasim about this option |
| Linux, and a run in CI | Push, when the maintainer says so |
