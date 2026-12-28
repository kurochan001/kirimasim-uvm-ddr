# Monitors of the DRAM commands and the checker ddr_rules

[日本語](d4-rules.ja.md) · This English text is the main version; where the two differ, this text holds.

Checked with: kirimasim 0.7.4.

The part of step D4 of the [plan](../ddr/PLAN.md#steps) that watches the commands to the DRAM. It was written from the specification alone, in a copy of the repository without the RTL of the controller, without its record and without the models of the PHY and of the DRAM. Nobody has reviewed it yet.

## The parts

| File in `tb/ddr/` | What it does |
| --- | --- |
| `ddr_rules_pkg.sv` | The form of a slot, the names of the rules, the settings and the counters, the limits and mode values of section 5.3 |
| `ddr_cmd_if.sv` | The stream from a monitor to its readers |
| `dfi_mon.sv` | Reads the four phases of each cycle at the PHY interface |
| `pin_mon.sv` | Reads the pins just before each rising edge of CK |
| `ddr_rules.sv` | The checker, for both places |

A slot is one DRAM clock. Both monitors give it in the same form, `slot_t`: the number of the slot, the time, the decoded command, bank, row, column and mode value, the pins as they were, and at the PHY interface the enables of the data. A READ or WRITE has the row that is open in its bank, so one slot has the whole address of a line. At the PHY interface the number is 4 times the cycle plus the phase, so a distance in slots needs no other rule there.

A cycle brings four slots at one moment, and an event would lose three of them. The monitor therefore writes into a ring of 16 and counts. Each reader keeps the number of what it has read, so any number of modules and classes can read one stream:

```systemverilog
int unsigned seen = 0;
slot_t s;
forever begin cmds.next_command(seen, s); /* ... */ end  // cmds: ddr_cmd_if or virtual ddr_cmd_if
```

`next_slot` gives every slot, `next_command` those with a command. A reader that falls more than 16 behind gets an error `STREAM`.

## How to connect them

```systemverilog
ddr_cmd_if phy_cmds (), pin_cmds ();
dfi_mon u_dfi_mon (.dfi(dfi), .out(phy_cmds));
pin_mon u_pin_mon (.pins(pins), .out(pin_cmds));
ddr_rules u_phy_rules (.in(phy_cmds), .lim(register_limits), .cfg(phy_cfg), .enable(ctrl_enable), .busy(status_busy),
                       .postpone(refresh_postpone));
ddr_rules #(.AT_PINS(1'b1)) u_pin_rules (.in(pin_cmds), .lim(device_limits(1600)), .cfg(pin_cfg));
```

- `lim` at the PHY interface has the values of the registers, at the pins those of the device. The registers have no field for TXPR, TMRD, TMOD, TZQINIT and TDLLK, so these come from `device_limits()` in both places.
- `enable` and `busy` are CTRL.ENABLE and STATUS.BUSY in the same cycle as the outputs of the block. The checker at the pins does not use them.
- `postpone` is REFRESH.POSTPONE. Without it the checker takes 7, and then only a debt of 8 is urgent.
- `pin_mon` gives each slot 1 ps after its edge, with the time of the edge. RESET_n may fall in the same time step, and then the reset comes first.
- Each slot has in `reset_ps` when RESET_n fell first after the slot before, or 0. CK may stand still for long, and RESET_n may fall more than once there.
- `dfi_mon` also gives the four slots of the cycle that ends with the edge of a reset. These commands stood at the PHY interface, but the pins never get them. Whoever compares the two streams has to leave them out.
- `phy_cfg = phy_settings(1600)` and `pin_cfg = pin_settings(1600)` switch on the rules that fit the place. `cfg.on` has one switch for each rule, and `start_rules()`, `limit_rules()` and `refresh_rules()` name groups. A test may make the waits of 200 us and 500 us shorter with `reset_low_ps` and `cke_low_ps`, and the interval of the device with `trefi_ps`.
- `u_phy_rules.log` is an object of the class `rule_log`, which a module and a class can both hold. For each rule it counts how often the rule was looked at (`used`), met exactly (`exact`) and broken (`broken`). `never_exact(set)` names the rules of a set that were never met exactly.

The checker is a module and no interface, because an interface with interface ports cannot be a virtual interface.

## The rules

A report is an `$error` that begins with the place and the name of the rule, such as `phy/TRCD: `. It names both commands, their slots, the distance and the limit, and the last six commands of the bank.

| Rules | Section | What they check |
| --- | --- | --- |
| PIN_X, STABLE, CMD_X, CODE, ODT | 2.4, 3, 5.3 | No X or Z, nothing that changes between the middle of a cycle and its end, only the commands of the table with their fixed address bits, ODT at 0 |
| RESET_LOW, CKE_WAIT, CK_STABLE, CKE_DES, CKE_DROP, CMD_CKE | 5.3 | The pins during the start |
| START_ORDER, MODE_VALUE, TXPR, TMRD, TMOD, TZQINIT, TDLLK, ENABLE_EARLY | 5.3 | The commands of the start, their order, values and waits |
| ACT_OPEN, RW_CLOSED, REF_OPEN, MRS_OPEN, ZQ_OPEN, ROW_UNUSED, REF_NEXT | 5.6, 5.8 | The state of the banks, and the REFRESH after a PRECHARGE that can only be for it |
| TRCD, TRAS, TRC, TRC_REF, TRRD_L, TRRD_S, TFAW, TRP, TRP_REF, TRP_MRS, TCCD_L_RD, TCCD_S_RD, TCCD_L_WR, TCCD_S_WR, TRTW, TWTR_L, TWTR_S, TRTP, TWR, TRFC | 5.7 | One name for each row of the table. TRC_REF and TRP_REF are the paths to a REFRESH, TRP_MRS is that to MRS and ZQCL |
| WRDATA_EN, RDDATA_EN, MASK_X, LINE_EARLY, LINE_LATE, LINE_NONE | 2.4, 9.3 | The data slots, and a line 1 to 16 cycles after the last data slot of its READ |
| IDLE_CMD, SW_ONLY, SW_PHASE | 2.4, 5.1, 5.2 | Who may send, and software in phase 0 alone |
| HANDOVER | 5.1 | TRC, TRP and TRFC are over before the first cycle in which the block is not busy after a disable |
| REF_EARLY, REF_DEBT, REF_GAP, REF_DRAIN | 5.1, 5.8 | Refresh against the programmed interval, also when no REFRESH ever comes |
| REF_IDLE, REF_URGENT, URGENT_CMD | 5.8 | The 40 cycles for a block that is not busy and for an urgent refresh, and no ACTIVATE, READ or WRITE for as long as it is urgent |
| DEV_POSTPONED, DEV_GAP, DEV_WINDOW, DEV_ROW | 5.8 | Refresh against the limits of the device, whoever sends the commands |

## Choices

- Each limit has the value of the time of the first command, as section 5.7 says.
- PRECHARGE of all banks counts for each open bank by itself, and for a closed bank not at all.
- The waits TXPR, TMOD, TZQINIT and TDLLK end with the first command that they concern, so one early command gives one report.
- After a disable nobody outside sees when the debt stops growing. The checker keeps an upper and a lower bound, and reports only what is wrong with both.
- A limit of REF_URGENT, REF_GAP or REF_DEBT that goes by after a disable stays open while it is wrong with the upper bound alone. An ACTIVATE, READ or WRITE shows that the refresh went on until then (5.1#5). A REFRESH that can only pay for an interval after the disable shows it for the end of this interval (5.8#2). Then the checker reports it. Without such a command it is forgotten with the next enable.
- REF_DEBT is judged 3 cycles after the end of an interval, because a refresh may be retired up to 3 cycles before its REFRESH. REF_DEBT and REF_GAP hold only with TRFC / 4 + 40 < TREFI, as section 5.8 says.
- The last value of a mode register counts. MODE_VALUE is judged at the next command that is no MRS, or when the block is enabled.
- Bit 8 of MR0 resets the DLL: it is the only bit that both values of section 5.3 have. A later write to MR0 without it leaves TDLLK as it is, and this bit is then not compared.
- STABLE looks at a field only where section 2.4 gives it a meaning: the code only with a command, and of it only the bits that the table specifies for this command, data and mask only in a data slot. RESET_n, CKE, CS_n and the enables always count. Every bit of the code still has to be 0 or 1 from the middle of the cycle to its end, which CMD_X looks at.
- The middle of a cycle is half the time between two rising edges of clk. The falling edge says nothing about it. The value just before the middle is the one that has to stay.
- The units that are retired are not visible in the two streams. A READ, WRITE or ACTIVATE while a refresh seems to be urgent is therefore reported only at the end of the third cycle after it, unless a REFRESH has come by then that shows a smaller debt. The report names the slot of the command.
- REF_IDLE, REF_URGENT, URGENT_CMD and REF_GAP give their verdict at the end of the last cycle or slot in time, with the registers of this moment. A reset, a disable or a request that comes after it changes nothing. A limit that has not gone by when a reset comes is not judged.
- A refresh is known to wait without a request only while STATUS.BUSY is 0. REF_IDLE says nothing about a busy block.
- The rules of the device begin with the first ACTIVATE after a reset of the DRAM, since there is nothing to keep before it. DEV_WINDOW always holds.
- After RESET_n is 0 the checker forgets the banks, the distances and the debt, also when CK stands still. When RESET_n falls more than once there, the first fall counts.
- At the PHY interface the commands of an enabled block count whatever RESET_n and CKE are, see [the block without a start](#the-block-without-a-start-of-the-dram).

## Four clarified clauses

On 2026-12-28, when most of this part was written, the coordinating session passed on four clarifications of the maintainer. The text of the specification has them by now.

| Clause | What it says | What it meant here |
| --- | --- | --- |
| 2.4 | RESET_n and CKE take the same delay to the pins as the commands | Read like this before. The start now also compares the waits that both places measure |
| 9.1 | A reset of the block resets the PHY. What is on its way is dropped, and the pins fall at once | Nothing to change. New parts reset the block while commands, data slots and a line are under way |
| 2.4, 9.3 | The outputs at the PHY interface are valid from the middle of the cycle to its end | `dfi_mon` reads at the end. In `ddr_mon` the values now settle just before the middle in half of the cycles |
| 5.3 | Software may write a mode register again before step 6 | Changed. The checker had reported the second write, compared each value, and counted TDLLK from every write to MR0 |

## Tests

The benches are in `tests/sims/ddr/`, and `tests/sims/sims_ddr_rules.py` registers them. The driver `slot_driver.sv` is written for these tests and sends the same slots to both places. Each part of a bench says in the log which reports must come, in a line such as `PART <name>: phy/TRCD pins/TRCD`. In the random bench each violation has such a line of its own, which comes after all reports about the slots before. The judge compares them by name, place and number, so a report too many fails as well as a missing one. After it `part_faults()` of `scripts/verdict.py`, which `scripts/mutate.py` uses, looks at the same log by name and place, and must find nothing either. It also sees that each rule is broken at least once in each place where it is looked at.

| Simulation | What it does | Result with seed 1 |
| --- | --- | --- |
| `ddr_mon` | Random slots, also with X, through both monitors, compared with what was driven. A bit that changes and comes back, in half of the cycles: in either half, over the middle, up to exactly the middle, and without a width. A third of these pulses are X or Z. The length of the cycle and the time of clk at 1 change now and then. A reset of the block 1 ps before an edge of CK, at the edge and 1 ps after it. The numbers of section 5.3 against the text of the specification | Pass, 213,643 comparisons |
| `ddr_rules_limits` | Each minimum at its limit and one clock below, alone, in all four phases, inside a group and between groups, for DDR4-1600, DDR4-2400 and 3 random settings of section 4.3. Then each limit that a register has, made greater and smaller between the two commands with a disable between them. TRCD, TRAS, TRTP and TWR need an open row, which an idle block does not have, so there the limits change without a disable | Pass, 4,141 checks in 2,077 parts, 2,076 reports, all wanted |
| `ddr_rules_state` | Codes, X, the state of the banks, data slots and lines with every setting of their three switches, pulses, the handover to software and its phase. An enabled block with RESET_n and CKE at 0, and with CKE alone at 0: its refreshes in time and late, its traffic across a disable, and a reset of the block | Pass, 603 parts, 638 reports, all wanted |
| `ddr_rules_start` | The start, each wait at its limit and one below | Pass, 253 parts, 395 reports, all wanted |
| `ddr_rules_refresh` | Both kinds of refresh limits at the limit and one above, across disable and enable, and with a reset or a disable just before and just after the limit. Two falls of RESET_n while CK stands still, and one fall exactly at the limit and 1 ps later | Pass, 202 parts, 145 reports, all wanted |
| `ddr_rules_deadlines` | The deadlines of a refresh in the last cycle in time and in the next one, for a POSTPONE of 0, 3 and 7, before and after a REFRESH, and across a disable. A request or a disable just after them. A READ or WRITE shortly before the REFRESH. All banks closed for requests while a refresh is due. A reset just before and just after each deadline. After a disable a REFRESH just in time and too late for the deadline, the 9 intervals and a debt of 9, with a later proof that the refresh went on and without one | Pass, 368 parts, 212 reports, all wanted |
| `ddr_rules_random` | Legal streams of a generator that knows the limits by itself and sends as early as they allow, then streams with single violations | Pass, 21,882 commands. 12 legal streams without a report, and 10 with 833 violations, each reported once in each place |
| `ddr_mon_late`, `ddr_rules_late` | `ddr_mon` again after 4500 s, and the parts of `ddr_rules_refresh` with a reset exactly 9 intervals after the ACTIVATE and 1 ps later | Pass, 213,643 comparisons, and 16 parts with 24 reports, all wanted |
| `ddr_rules_full_1600`, `ddr_rules_full_2400`, `ddr_rules_full_refresh` | The waits of 200 us and 500 us, and the interval of 7.8 us, at full length | Pass, 1, 1 and 4 parts |

In the legal streams for DDR4-1600 and DDR4-2400 each of the 20 rules of section 5.7 is met exactly in both places, and no rule reports. These streams have a TREFI of 300 cycles, so that refreshes are frequent. Two more have the real interval.

The first seven also pass with the seeds 2 to 5, and the random streams with 2 to 16. The full length was run with seed 1 alone.

The seeds found three faults of the random bench, all corrected:

- In 3 streams the checker reported REF_DRAIN and the generator did not expect it. The generator had sent a READ after the disable and after the end of an interval, without paying for this interval. By 5.1#5 the refresh goes on until then, so the checker was right. The generator now also serves some commands after the disable.
- One DEV_GAP came between two parts, where the bench did not look: it had shortened the interval of the device while the DRAM still kept data. The DRAM is now reset first, and the driver complains about each report between two parts.
- With one seed the legal streams never met TRC exactly, and with another TRC was broken less often than the bench demands. The generator now opens, reads, closes and opens one bank as early as it may, now and then.

## Planted bugs

`python3 scripts/mutate.py --out work/mutants` finds all 66 of them, with the scripts as they are at `f9cb710`. Of a log with parts it counts only what a part did not announce.

| Patch | Bug | Found by |
| --- | --- | --- |
| `ddr_cmd_if_closed_row` | A READ to a closed bank gets the row that was open before | `ddr_mon` |
| `ddr_cmd_if_last_fall` | Of several falls of RESET_n between two slots the last one counts | `ddr_rules_refresh` |
| `ddr_rules_all_closed` | A PRECHARGE of all banks counts as one for a REFRESH whenever a refresh is due | `ddr_rules_deadlines` |
| `ddr_rules_debt_draining` | A debt of 9 counts only when it is sure at once | `ddr_rules_deadlines` |
| `ddr_rules_gap_draining` | After a disable nobody looks at the 9 intervals | `ddr_rules_deadlines` |
| `ddr_rules_gap_late` | The 9 intervals are judged one slot late, so that a disable hides them | `ddr_rules_refresh` |
| `ddr_rules_handover_trp` | The control may go to software before TRP is over | `ddr_rules_state` |
| `ddr_rules_idle_excused` | A request or a disable after the 40 cycles excuses the REFRESH that has not come | `ddr_rules_deadlines` |
| `ddr_rules_idle_requests` | The 40 cycles of an idle block count from the end of the interval, also while requests waited | `ddr_rules_deadlines` |
| `ddr_rules_idle_retired` | An idle block has 3 cycles more for its REFRESH, as if the retirement counted | `ddr_rules_deadlines` |
| `ddr_rules_late_forgiven` | A REFRESH that comes too late after a disable takes away what was found before it | `ddr_rules_deadlines` |
| `ddr_rules_limit_later` | A limit has the value of the time of the second command, not of the first | `ddr_rules_limits` |
| `ddr_rules_line_switch` | Without LINE_LATE no READ waits for its line | `ddr_rules_state` |
| `ddr_rules_minimum_le` | A distance that meets its limit exactly is reported | `ddr_rules_random` |
| `ddr_rules_mode_first` | Of two writes to a mode register the first value holds | `ddr_rules_start` |
| `ddr_rules_never_proven` | An enable keeps what the drain before left open | `ddr_rules_deadlines` |
| `ddr_rules_never_refreshed` | A block that sends no REFRESH at all is not reported for the gap | `ddr_rules_refresh` |
| `ddr_rules_next_column` | After a PRECHARGE of the idle block a READ or WRITE may come before the REFRESH | `ddr_rules_state` |
| `ddr_rules_next_forgotten` | A disable forgets that a REFRESH has to be the next command | `ddr_rules_state` |
| `ddr_rules_next_software` | A command of software counts as the next one after a PRECHARGE for a REFRESH | `ddr_rules_state` |
| `ddr_rules_no_start` | The commands of an enabled block count only when the DRAM has been started | `ddr_rules_state` |
| `ddr_rules_no_start_drain` | Without a start of the DRAM a disable ends the work of the block at once | `ddr_rules_state` |
| `ddr_rules_no_start_reset` | A reset of the block that no pin shows leaves the banks open | `ddr_rules_state` |
| `ddr_rules_older_forgotten` | Of the commands to several banks only the last one counts, also when an older one holds for longer | `ddr_rules_limits` |
| `ddr_rules_paying_refresh` | A REFRESH that can only pay for an interval after the disable does not show that the refresh went on | `ddr_rules_deadlines` |
| `ddr_rules_pkg_zqcl` | ZQCL is decoded without A10 | `ddr_mon` |
| `ddr_rules_prea_bank` | PRECHARGE of all banks forgets bank 7 | `ddr_rules_limits` |
| `ddr_rules_read_slots` | The data slots of a READ are expected after CWL | `ddr_rules_state` |
| `ddr_rules_reset_command` | The verdict about a command while a refresh is urgent comes one cycle late, so that a reset hides it | `ddr_rules_deadlines` |
| `ddr_rules_reset_device` | A reset hides that a limit of the device had gone by | `ddr_rules_refresh` |
| `ddr_rules_reset_line` | A reset hides that a line has not come in time | `ddr_rules_state` |
| `ddr_rules_reset_pulse` | A reset while CK stands still is missed | `ddr_rules_start` |
| `ddr_rules_reset_slots` | A reset keeps the data slots that are still to come | `ddr_rules_start` |
| `ddr_rules_reset_slot` | The limits of the device are judged at the slot after the reset, not at its time | `ddr_rules_refresh` |
| `ddr_rules_retired_longer` | A unit may be retired 4 cycles before its REFRESH | `ddr_rules_deadlines` |
| `ddr_rules_retired_never` | A REFRESH soon after a READ or WRITE does not show that the urgency had ended | `ddr_rules_deadlines` |
| `ddr_rules_software_phase` | Software may send in phase 1 too | `ddr_rules_state` |
| `ddr_rules_tccd_group` | A READ after a READ of the other group is held to the limit inside a group | `ddr_rules_random` |
| `ddr_rules_tdllk_any` | Every write to MR0 starts TDLLK again, also one that does not reset the DLL | `ddr_rules_start` |
| `ddr_rules_tfaw_three` | TFAW is measured from the third ACTIVATE before, not from the fourth | `ddr_rules_limits` |
| `ddr_rules_tick_after` | A REFRESH at the very end of an interval of the device is counted before this interval | `ddr_rules_refresh` |
| `ddr_rules_told_for_good` | After an overdue refresh and a reset, the next overdue one is not reported | `ddr_rules_deadlines` |
| `ddr_rules_trc_refresh` | The wait from an ACTIVATE to a REFRESH looks at bank 0 alone | `ddr_rules_limits` |
| `ddr_rules_trfc_changed` | TRFC is taken when the next command comes, so a register written meanwhile changes it | `ddr_rules_limits` |
| `ddr_rules_trp_zqcl` | The wait from a PRECHARGE holds for MRS, but not for ZQCL | `ddr_rules_limits` |
| `ddr_rules_twtr_burst` | The wait from a WRITE to a READ begins at the first data slot, not after the last | `ddr_rules_limits` |
| `ddr_rules_unproven` | A limit that goes by after a disable is reported although nobody knows whether the refresh still ran | `ddr_rules_deadlines` |
| `ddr_rules_unused_row` | Any command after the PRECHARGE of an unused row excuses it, not a REFRESH alone | `ddr_rules_state` |
| `ddr_rules_urgent_anew` | A refresh that is urgent anew does not get its first cycles again | `ddr_rules_deadlines` |
| `ddr_rules_urgent_late` | An urgent refresh has one cycle more | `ddr_rules_deadlines` |
| `ddr_rules_urgent_stop` | The traffic may go on for one cycle more after the refresh has become urgent | `ddr_rules_deadlines` |
| `ddr_rules_urgent_trfc` | The 40 cycles of an urgent refresh do not wait for the end of TRFC | `ddr_rules_deadlines` |
| `ddr_rules_window` | 17 refreshes in two intervals are accepted | `ddr_rules_refresh` |
| `dfi_mon_middle` | A change exactly in the middle of the cycle is in time | `ddr_mon` |
| `dfi_mon_no_width` | A pulse without a width counts | `ddr_mon` |
| `dfi_mon_open_bits` | The bits that the table of section 2.4 leaves open have to be stable too | `ddr_mon` |
| `dfi_mon_period` | The middle is that of a clock of 5 ns, whatever the length of the cycle | `ddr_mon` |
| `dfi_mon_pulse` | A signal that comes back before the end of the cycle has not changed | `ddr_mon` |
| `dfi_mon_phase` | The slot number of a command at the PHY interface has no phase | `ddr_mon` |
| `dfi_mon_real_time` | The monitor of the PHY interface keeps the time as a real number of ns | `ddr_mon_late` |
| `dfi_mon_vague_end` | An X in the code of a command counts only at the end of the cycle | `ddr_mon` |
| `dfi_mon_vague_middle` | An X in the code of a command that goes exactly in the middle of the cycle is in time | `ddr_mon` |
| `pin_mon_cke` | The monitor of the pins decodes commands while CKE is 0 | `ddr_mon` |
| `pin_mon_edge` | The monitor of the pins samples at the falling edge of CK_t | `ddr_mon` |
| `pin_mon_real_time` | The monitor of the pins keeps the time as a real number of ns | `ddr_rules_late` |
| `pin_mon_reset_edge` | A command at the edge of CK at which RESET_n falls counts | `ddr_mon` |

## Answers to the questions

This session had 14 questions to the specification. They are Q-11 to Q-24 of the questions of the project, and Codex has answered them in the name of the maintainer. The coordinating session passed the answers on. The checker had read 12 of them in the same way. The numbers of the clauses are those of the new text.

| Question | Clause | Answer | In the checker |
| --- | --- | --- | --- |
| Q-11 | 5.7#23 | Each limit has the value that the registers had when the first command was sent. For WRITE to READ and WRITE to PRECHARGE this includes CWL | Changed. Only TRFC was read like this before |
| Q-12 | 5.7#9, 5.7#22 | A PRECHARGE of one bank always counts, one of all banks for the open banks alone | As before. For the enable a PRECHARGE of all banks by software had not counted. It does now |
| Q-13 | 5.7#11 | PRECHARGE to MRS and ZQCL, any bank: TRP | New rule TRP_MRS |
| Q-14 | 5.8#2 | A REFRESH comes at the earliest in the cycle that begins with the edge that ends the interval | As before |
| Q-15 | 5.8#10 | The limits of the device count from the first ACTIVATE after a reset of the DRAM | As before |
| Q-16 | 5.8#10 | The 17th REFRESH exactly 2 × tREFI after the first is allowed | As before |
| Q-17 | 5.8#10 | 8 refreshes ahead of time count for later ones, as a setting | As before, `ahead` |
| Q-18 | 5.8#2, 5.8#10 | The gap below 9 intervals and the debt below 9 both hold | As before |
| Q-19 | 5.6#6 | No command comes between the PRECHARGE of an unused row and the REFRESH | As before |
| Q-20 | 5.1#6 | The two bounds of the debt after a disable stay | As before |
| Q-21 | 5.3#2 | CK is stable up to the edge that sees CKE at 1 | As before |
| Q-22 | 5.3#18 | A later write to MR0 may leave out the reset of the DLL. The other bits are those of the table | As before |
| Q-23 | 5.3#18 | A write to a mode register after step 6 is outside of the document | As before, no report |
| Q-24 | 5.3#17 | TDLLK holds for all commands but MRS and ZQCL, and for the enable | As before |

With other limits meanwhile, an older command can hold for longer than the last one. The checker therefore keeps, for each rule and bank, the first command whose distance ends latest. TRCD, TRAS, TRTP and TWR belong to one opening of a row and begin again with each ACTIVATE.

Q-13 and Q-17 have been compared with the public document [2] by Codex, not by this session. Q-25 came later: when the edge of CK for a slot falls on the edge of clk that samples rst_n at 0, the reset comes first, and neither this slot nor those on their way count.

## After the review

Codex has reviewed step D4. This session was given the rows about the checker and its monitors, and later a new sentence of section 5.6. It compared each with the specification, and each was right. For the rows 4 and 8 the new tests first failed with the checker as it was. A second look at these corrections has a section of its own below.

| Row | Clause | What was found | What has changed |
| --- | --- | --- | --- |
| 1 | 5.7#11 | A PRECHARGE started no wait for MRS and ZQCL | Q-13 had added TRP_MRS before the row came. New: the two commands 8 and 12 clocks after a PRECHARGE with a TRP of 11, all in phase 0 |
| 2 | 5.7#23 | The second command supplied the limit | Q-11 had changed this for every row of the table, in both directions and with an older, longer limit. New: the same three for the wait before the enable |
| 3 | 9.1#2, Q-25 | A command counted when RESET_n fell at its edge of CK | `pin_mon` gives this slot without a command and with RESET_n at 0 |
| 4 | 5.8#10 | With 8 refreshes ahead of time, a REFRESH exactly at the end of an interval counted for nothing, and a later report was wrong | Such a REFRESH pays for this interval |
| 5 | 2.4, 5.4 | Legal timing does not show that a command goes to the right address | `slot_t.row` has the open row for READ and WRITE. The comparison with the AXI bursts is work for D5 |
| 6 | 2.4#4, #5, #22 | A pulse in the second half of a cycle was missed | `dfi_mon` keeps each change after the middle, and STABLE reports those that have a meaning |
| 7 | 5.1#8, 5.2#3, 5.8#7, 5.8#8 | The checker did not look at the handover, the phase of software and the deadlines of a refresh | HANDOVER, SW_PHASE, REF_IDLE, REF_URGENT and URGENT_CMD |
| 8 | 9.3#2, 9.3#3 | With LINE_LATE off, LINE_NONE reported each right line | The lines are followed whatever is on, and a switch concerns its own reports alone |
| none | 5.6#9 | New sentence: after a PRECHARGE for a REFRESH, this REFRESH is the next command | REF_NEXT |

The commands do not say what a PRECHARGE is for, so only a part of 5.6#9 can be judged:

- At both places the PRECHARGE of a row without a READ or WRITE can only be for a REFRESH (5.6#6). ROW_UNUSED has looked at it before.
- At the PHY interface the same holds for a PRECHARGE while CTRL.ENABLE is 1 and STATUS.BUSY is 0. No request waits then, so none needs another row (5.6#4). This is REF_NEXT. At the pins nobody sees STATUS.BUSY.
- While a refresh is urgent, URGENT_CMD reports every ACTIVATE, READ and WRITE, whatever the PRECHARGE was for.
- It cannot be judged for a used row of a busy block. The PRECHARGE may have made room for another row, for a request that still waits when the REFRESH comes. STATUS.BUSY is also 1 while a burst is outstanding and nothing waits, and for up to 4 cycles after the last reason (5.1#14), so such a PRECHARGE goes unjudged too. A bench that knows the requests can tell.

This session had three more questions, Q-32 to Q-34. The coordinating session passed on the answers:

| Question | Clause | Answer | In the checker |
| --- | --- | --- | --- |
| Q-32 | 5.8#7, 5.8#8 | The edge at which a refresh becomes urgent begins the first cycle with the greater debt, as 5.8#11 says for the debt | With T for this cycle, an ACTIVATE, READ or WRITE is reported from T + 2 on, and a REFRESH after T + 39. Both had come one cycle later |
| Q-33 | 5.8#8 | The 40 cycles hold for the REFRESH at the PHY interface, not for the retirement of its unit | The limit of an idle block is T + 39 too. It had been T + 42 |
| Q-34 | 5.6#4, 5.6#9 | What 5.6#9 says holds, and no more. A PRECHARGE of all banks for requests that wait stays legal, also while a refresh is due | As before. New: a test that this is not reported |

T is the first cycle after the edge at which the reason for the REFRESH came, or the first one that begins after TRFC of the REFRESH before.

HANDOVER reads 5.1#8 with 5.1#9 and 5.1#13: STATUS.BUSY is 1 for as long as the block has not ended its work, and the three waits belong to this work. So each wait is over at phase 0 of the first cycle with STATUS.BUSY at 0.

These parts of row 7 need more than the two streams, and remain for D5: the first four cycles after the write to SW_CMD, its WAIT and one command for each write need the APB; the deadline of a busy block that has no waiting request needs the AXI bursts; retirement and REF_LATE need the registers. So do CL and CWL of LAT against the mode registers at the enable.

## After the second look

Codex has looked at the monitors and the checker again, before the answers to Q-32 to Q-34 were in. This session was given the points 9 to 15 and a list of earlier checks. The coordinating session also passed on the questions Q-35 to Q-37 of the author of the models, with their answers. The specification has not changed for them. Each point was compared with the specification, and each holds. The new tests first failed with the checker and the monitor as they were.

| Point | Clause | What was found | What has changed |
| --- | --- | --- | --- |
| 9 | 5.8#8 | The deadlines came up to 3 cycles late | Settled with Q-32 and Q-33 |
| 9 | 5.8#8 | A request or a disable in the cycle after the 40 cycles hid that no REFRESH had come | REF_IDLE judges the cycles that have gone by before it looks at the new one |
| 10 | 5.8#2, 5.8#7 | A READ was reported although the unit may have been retired before it, up to 3 cycles before its REFRESH | URGENT_CMD waits for a REFRESH. It asks whether the debt can have been small enough in the cycle of the command or in the two before it, because the first two cycles of an urgent refresh are free |
| 11 | 5.6#9 | After a disable and an enable nothing had to follow the PRECHARGE of the idle block | The next command of the block counts, also after a disable. The commands of software between the two are none of the block |
| 12 | 2.4#4, Q-36 | The middle was taken from the falling edge of clk, and a change exactly there passed | The middle is half the time between two rising edges, and a change at this moment is too late |
| 13 | 2.4#4 to 2.4#15, Q-35 | A bit that has no meaning in a command had to be stable | Only the bits that the table specifies count |
| 14 | 2.4#4, Q-37 | A change that is taken back in the same moment was reported | Of the values within one moment only the last one counts |
| 15 | none | A planted bug could count as found by a report that its part had announced | Settled with the place at the start of each report. With the Expects of the reviewer's experiment `scripts/mutate.py` now says MISSED |

Point 11 follows the words of 5.6#9, which name no exception. One case is hard on the block: it closes a used row for a refresh that is not due yet, and is then disabled. It may send no REFRESH for a debt of 0 (5.8#2), and after the enable the next one is due only after a whole interval. Until then it would have to leave all requests waiting. This session asked whether 5.6#9 holds there too, which is Q-38. The answer is yes, as recommended: the REFRESH is still the next command. A block that closes a row for a refresh only when one is due never meets this case. The specification needs no new text, and the checker reports it.

`postpone` has to be connected in the bench of D5. Without it the checker looks only at a debt of 8.

## After the third look

Codex has looked at the corrections of the second look. The cases of the points 9 to 15 now behave as they should. Two new points were given to this session. Both were compared with the specification, and both hold. The new tests first failed with the checker and the monitor as they were.

| Point | Clause | What was found | What has changed |
| --- | --- | --- | --- |
| 16 | 5.8#2, 5.8#7, 5.8#8 | A reset in the cycle after a limit hid that the limit had gone by: REF_IDLE, REF_URGENT and URGENT_CMD | The verdict comes at the end of the last cycle in time. In the cycle of the reset it would be too late, because POSTPONE has its value after a reset there |
| 17 | 2.4#4, 2.4#5 | A bit that the table leaves open was X for a while in the second half of the cycle, and nobody reported it | `dfi_mon` keeps whether a code had an X or Z from the middle on, with the value that stands in the middle, and CMD_X reports it. Such a bit may still change between 0 and 1 |

This session looked for the same fault as in point 16 elsewhere, and found it in three more places. All are corrected and have tests:

- REF_GAP lost its verdict with a reset and also with a disable in the first slot after the 9 intervals.
- LINE_LATE lost it with a reset in the 17th cycle after the last data slot of the READ.
- DEV_POSTPONED, DEV_GAP and DEV_ROW lost it at the pins when the limit had gone by between the last edge of CK and the fall of RESET_n, for example while CK stood still.

The new tests also found a fault that nobody had named. After an overdue refresh without any REFRESH, REF_URGENT stayed silent also after a reset or a disable and the next enable, until a REFRESH came. An enable now begins anew.

## After the fourth look

Codex has looked at the corrections of the third look. The points 16 and 17 are settled. Two new points were given to this session, and the bench of D5 found a third fault. Each was compared with the specification, and each holds. The new tests first failed with the checker as it was.

| Point | Clause | What was found | What has changed |
| --- | --- | --- | --- |
| 21 | 5.1#5 to 5.1#7, 5.8#8, 5.8#10 | After a disable a REFRESH came too late, and only then an ACTIVATE showed that the refresh had gone on. The REFRESH had taken the evidence away, and REF_URGENT and REF_GAP said nothing | What has gone by stays open until a command shows that the refresh went on. Without one nothing is reported: only one refresh might have been due (Q-20) |
| 22 | 5.8#10, 9.1#2 | RESET_n fell twice while CK stood still, and the limits of the device were judged at the second fall | Each slot has the time of the first fall. The waits of the start still count from the last change |
| D5 | 5.8 | With RESET_n and CKE at 0 the checker judged the intervals of an enabled block but did not count its commands, so it reported a REFRESH as missing that had come | The commands of an enabled block count in any case |

This session looked for the same faults elsewhere:

- REF_DEBT had the fault of point 21 too.
- A REFRESH can be the evidence by itself. When it can only pay for an interval that ended after the disable, this interval has counted, and the REFRESH may be late for it. An older test had such a stream and called it legal: its ninth REFRESH showed that the refresh ran for 9 intervals without one. The part in time now has 8.
- The third fault concerned REF_URGENT, REF_GAP and REF_DEBT as well. A REFRESH before its time and a distance that is too short went unseen, and each READ and WRITE was reported as data slots and a line that belong to no command.

### The block without a start of the DRAM

Section 5.8 does not ask for PINS. But software has to complete the start before the first enable after a reset of the DRAM (9.2#1), and without it the behaviour of the block is not specified until the next reset (9#1). So the specification asks nothing of the block there, and a report is no proof of a fault. START_ORDER and CMD_CKE say that the start is missing. A test that switches them off gets the other rules as if the start had been made. Whether this is wanted was the question Q-40. The answer is yes, as recommended: the checker goes on judging, and a report there proves no fault of the RTL by itself.

With RESET_n at 0 all the time, no pin shows a reset of the block. The checker takes it from a block that is idle in the first cycle after CTRL.ENABLE was 1 (5.1#13). While the block ends its work a reset looks like the end of this work, so REF_DRAIN and HANDOVER are not judged there.

## After the fifth look

Codex has looked at the corrections of the fourth look. The points 21 and 22 and the answer to Q-40 are settled. One new point was given to this session. It holds, and the new tests first failed with the monitors as they were.

| Point | Clause | What was found | What has changed |
| --- | --- | --- | --- |
| 26 | 2.4#4, 5.8#10 | Both monitors took the time as a real number of ns. After about 4400 s such a number has steps of almost 1 ps, so a time could be 1 ps wrong. A reset 1 ps after the 9 intervals of the device went unseen, one exactly at their end was reported, and STABLE took a change in the middle of the cycle for one before it, or the other way round | The monitors count in whole ps |

The checker calculates with whole numbers everywhere, so nothing had to change there. With `+AFTER=<seconds>` the bench of the monitors and those of the checker now begin that much later. The bench of the monitors compares the time of each slot with a clock in whole ps.

Codex has looked at this correction too, in the sixth look. Point 26 is settled, and there is no new finding. No point about the monitors and the checker is open.

## What this session has seen

The context of this session was four times replaced by a summary. For the time before, this list relies on these summaries and may miss a file. The full transcript lies outside the copy and was not opened.

Shown at the start, without being asked for, from the original repository:

- its CLAUDE.md, AGENTS.md and HANDOFF.md, and the global instructions of the user, which are about a command line tool. HANDOFF.md sums up D2: the number of files, formal targets and planted bugs, one fault of the design that could keep read bursts waiting for ever, 17 weak checks, the names `mc_errlog`, `mc_stats` and `mc_sched_reset`, and that every limit of section 7.2 holds;
- the state of git there, with the first lines of the last five commits. They are about the interfaces and about the models of the PHY and of the DRAM with their benches. One says that most reads of the bench of the PHY find written lines;
- the lists of the tools and skills on offer. Later, messages of the system named two other running sessions, for the models of D4 and for the environment, driver and scoreboard of D5. A memory was on offer. No content of it was shown, and as far as this session knows, none was read.

Before the last changes a newer HANDOFF.md was shown in the same way. It adds that the agent of D3 is written, with 12 planted faults, and that D2 has 25 planted bugs. The messages of the coordinating session gave the four clarified clauses, the 14 answers, and that the shared unit test on the main branch accepts these planted bugs.

After the second summary of the context, this was new:

- the rows 1, 2, 4, 7 and 8 of the review of D4, in a file outside the copy, and the rows 3, 5 and 6 as Codex wrote them for the author of the checker, in one file of the original repository. The second one has a paragraph on what Codex compared by itself. The review and the file beside it, for the model, were not opened;
- Q-25, and the new sentences 5.6#9, 5.8#11, 5.9#8 and 5.10#10, in messages of the coordinating session;
- the state of git of the original repository once more, with the names of changed files and planted bugs of D2, such as `mc_queue.sv`, `mc_check_pkg.sv` and `queue_slot_port.patch`, and the first lines of five commits about the reviews of D2, D3 and D4. No content of these files was shown;
- the list of tools and skills on offer once more, none of which was used but the shell and the reader of files;
- a third HANDOFF.md of the original repository, shown without being asked for, after the corrections of the review and before the answers to Q-32 to Q-34 went into the checker. It says that D2 had a second fault, `TFAW` not held over a quick disable and enable, which the bench of D5 found. The checker had tests of TFAW over a disable before that, and nothing was changed for it. It also says that D2 has 33 planted bugs and D3 21, and how often each step was reviewed. The state of git there came with it: the names of four changed files, of the RTL and of its benches, and the first lines of five commits about D2, D3 and the models;
- the messages of the coordinating session with the answers to Q-32 to Q-34, on how `scripts/verdict.py` reads the logs of this checker, and with the questions Q-35 to Q-37 and their answers;
- the part of the second look about the monitors and the checker, in a file outside the copy. No other file of this look was opened. The part names the commit that was reviewed, and what the reviewer ran;
- the answer to Q-38, in a message of the coordinating session, and with it a fourth HANDOFF.md, shown without being asked for. It has newer numbers of looks and planted bugs of D2 and D3. For this answer the copy was brought up to the main branch, with only those files in its working tree that it had before. Git showed the names and the lengths of two benches of the models, and no content of them;
- the points of the third look for the monitors and the checker, in the same file outside the copy. For them the copy was brought up to `64d3ef8`, and later to `80a5899`, in the same way, with `scripts/detection.py` as the one new file. Git also showed the first line of this commit, which is about the third look at D4;
- the points of the fourth look for the monitors and the checker, in the same file. For them the copy was brought up to `9b4787e` in the same way. The fault that the bench of D5 found came in a message of the coordinating session;
- a fifth HANDOFF.md, shown without being asked for. It says that later looks at D2 found 18 more points of its checks and that none is open, that D2 has 37 planted bugs, of which 20 also break a property, and D3 24, and it names the directories of D5 and its 12 tests. The first lines of five commits came with it. Two are about the models: one counts the steps of the PHY in whole ps, one answers no READ of a DRAM that was never reset;
- by mistake, a few lines about a file of the models. This session listed the processes of the machine to see its own runs, and the list had the command of another session in it. It changes the unit of time in `ddr_phy.sv` and says why. The file was not opened, and nothing here was changed for it. The fifth look later asked the same change of the monitors, with the reason and the way to do it;
- the point of the fifth look for the monitors, in the same file, and the answer to Q-40 in a message of the coordinating session. It also says that the test `t_registers` of D5 now starts the DRAM first. The copy was brought up to `f9cb710` in the same way. Git showed the names of the two benches of the models once more, and how many of their lines had changed;
- the part of the sixth look for the monitors and the checker, in the same file. For it the copy was brought up to `b6439fe` in the same way.

Opened in the copy:

- the specification `vplan/spec.txt`, the items, `tb/ddr/ddr_pkg.sv`, `dfi_if.sv` and `ddr4_if.sv`;
- of the scripts, `scripts/mutate.py`, `tools/local_ci.py`, `tools/check_docs.py`, `tests/test_mutate.py`, and in `tests/sims/` `harness.py`, `run.py`, `sims_common.py` and `sims_ddr_mc.py`. The last one names the simulations of the RTL, whose files the copy does not have;
- the first lines of `docs/notes/d0-trials.md` and of `m6-formal.md`, `docs/strategy/blocks.toml`, and lines of other documents that a search found. The rules of the work also name the plan, `docs/notes/tool-gaps.md` and `tb/agents/axi4_mem/` to read. Whether and how far they were read, the summary does not say.

Outside the copy:

- the file with the rules of this work was read;
- kirimasim 0.7.4, Python and the usual tools of the shell, such as git and patch, were run. The checks of the repository may have started tools of `KIRIMA_TOOLS`;
- for the answers to the questions, the coordinating session told this session to take three files from the original repository, and it did so with git: `vplan/spec.txt`, `vplan/spec.json` and `vplan/ddr_mc_items.sheets.toml` of the commit "Let each limit keep its value". Git searched the history for this one title and printed its number. Later it took six files of `b8ff664` in the same way: these three, `vplan/ddr_mc_items.toml`, `scripts/mutate.py` and `scripts/verdict.py`, which the second script needs. It also compared `scripts/sim.py`, `scripts/toolchain.py` and `scripts/copies.py`, which had not changed. For the new judge of planted bugs it took `scripts/mutate.py` and `tests/test_mutate.py` of `c378332`, and compared `scripts/verdict.py` and `scripts/sim.py`, which had not changed. Later it took `scripts/verdict.py` of `0a8e21e`;
- as far as this session knows, nothing else was opened: no other file of the original repository, not the copy of the other session, not the RTL, its record or its review, nothing on the web, and no source of another controller, model or checker. What the model behind this session has learned in its training cannot be listed.

## Not confirmed

| What | How to check it |
| --- | --- |
| The checker with the RTL and with the models of the PHY and of the DRAM | Connect it in the bench of D4 or D5 and run it |
| Use from UVM. A plain class reads the streams in `ddr_mon` | The first UVM monitor of D5 |
| Data and strobes at the pins, the address of a command, and what row 7 of the review leaves for D5 | These parts do not check them. The model of the DRAM, the scoreboard or properties have to |
| The deadlines, the handover and the phase of software with random streams. Only the directed tests break them. The random bench keeps STATUS.BUSY at 1 and does without SW_PHASE | The bench of D5 with the RTL |
| Mode values for other settings than the two of section 5.3 | Give them in `cfg.mode`, or switch them off in `cfg.mode_on` |
| The simulations `apb`, `axi4_mem`, `irq`, `new_agent` and `reuse`, and the checks that need UVM. The copy has no UVM library | Run `python3 tools/local_ci.py` in the full repository |
