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
| `pin_mon.sv` | Reads the pins at each rising edge of CK |
| `ddr_rules.sv` | The checker, for both places |

A slot is one DRAM clock. Both monitors give it in the same form, `slot_t`: the number of the slot, the time, the decoded command, bank, row, column and mode value, the pins as they were, and at the PHY interface the enables of the data. At the PHY interface the number is 4 times the cycle plus the phase, so a distance in slots needs no other rule there.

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
ddr_rules u_phy_rules (.in(phy_cmds), .lim(register_limits), .cfg(phy_cfg), .enable(ctrl_enable), .busy(status_busy));
ddr_rules #(.AT_PINS(1'b1)) u_pin_rules (.in(pin_cmds), .lim(device_limits(1600)), .cfg(pin_cfg));
```

- `lim` at the PHY interface has the values of the registers, at the pins those of the device. The registers have no field for TXPR, TMRD, TMOD, TZQINIT and TDLLK, so these come from `device_limits()` in both places.
- `enable` and `busy` are CTRL.ENABLE and STATUS.BUSY in the same cycle as the outputs of the block. The checker at the pins does not use them.
- `phy_cfg = phy_settings(1600)` and `pin_cfg = pin_settings(1600)` switch on the rules that fit the place. `cfg.on` has one switch for each rule, and `start_rules()`, `limit_rules()` and `refresh_rules()` name groups. A test may make the waits of 200 us and 500 us shorter with `reset_low_ps` and `cke_low_ps`, and the interval of the device with `trefi_ps`.
- `u_phy_rules.log` is an object of the class `rule_log`, which a module and a class can both hold. For each rule it counts how often the rule was looked at (`used`), met exactly (`exact`) and broken (`broken`). `never_exact(set)` names the rules of a set that were never met exactly.

The checker is a module and no interface, because an interface with interface ports cannot be a virtual interface.

## The rules

A report is an `$error` that begins with the name of the rule. It names both commands, their slots, the distance and the limit, and the last six commands of the bank.

| Rules | Section | What they check |
| --- | --- | --- |
| PIN_X, CMD_X, CODE, ODT | 2.4, 3, 5.3 | No X or Z, only the commands of the table with their fixed address bits, ODT at 0 |
| RESET_LOW, CKE_WAIT, CK_STABLE, CKE_DES, CKE_DROP, CMD_CKE | 5.3 | The pins during the start |
| START_ORDER, MODE_VALUE, TXPR, TMRD, TMOD, TZQINIT, TDLLK, ENABLE_EARLY | 5.3 | The commands of the start, their order, values and waits |
| ACT_OPEN, RW_CLOSED, REF_OPEN, MRS_OPEN, ZQ_OPEN, ROW_UNUSED | 5.6, 5.8 | The state of the banks |
| TRCD, TRAS, TRC, TRC_REF, TRRD_L, TRRD_S, TFAW, TRP, TRP_REF, TCCD_L_RD, TCCD_S_RD, TCCD_L_WR, TCCD_S_WR, TRTW, TWTR_L, TWTR_S, TRTP, TWR, TRFC | 5.7 | One name for each row of the table. TRC_REF and TRP_REF are the paths to a REFRESH |
| WRDATA_EN, RDDATA_EN, MASK_X, LINE_EARLY, LINE_LATE, LINE_NONE | 2.4, 9.3 | The data slots, and a line 1 to 16 cycles after the last data slot of its READ |
| IDLE_CMD, SW_ONLY | 2.4, 5.1 | Who may send |
| REF_EARLY, REF_DEBT, REF_GAP, REF_DRAIN | 5.1, 5.8 | Refresh against the programmed interval, also when no REFRESH ever comes |
| DEV_POSTPONED, DEV_GAP, DEV_WINDOW, DEV_ROW | 5.8 | Refresh against the limits of the device, whoever sends the commands |

## Choices

- A limit is taken when the second command comes. TRFC alone has the value of the time of its REFRESH.
- PRECHARGE of all banks counts for each open bank by itself, and for a closed bank not at all.
- The waits TXPR, TMOD, TZQINIT and TDLLK end with the first command that they concern, so one early command gives one report.
- After a disable nobody outside sees when the debt stops growing. The checker keeps an upper and a lower bound, and reports only what is wrong with both.
- REF_DEBT is judged 3 cycles after the end of an interval, because a refresh may be retired up to 3 cycles before its REFRESH. REF_DEBT and REF_GAP hold only with TRFC / 4 + 40 < TREFI, as section 5.8 says.
- The last value of a mode register counts. MODE_VALUE is judged at the next command that is no MRS, or when the block is enabled.
- Bit 8 of MR0 resets the DLL: it is the only bit that both values of section 5.3 have. A later write to MR0 without it leaves TDLLK as it is, and this bit is then not compared.
- The rules of the device begin with the first ACTIVATE after a reset of the DRAM, since there is nothing to keep before it. DEV_WINDOW always holds.
- After RESET_n is 0 the checker forgets the banks, the distances and the debt, also when CK stands still.

## Four clarified clauses

On 2026-12-28, when most of this part was written, the coordinating session passed on four clarifications of the maintainer. The text of the specification in the copy did not have them yet.

| Clause | What it says | What it meant here |
| --- | --- | --- |
| 2.4 | RESET_n and CKE take the same delay to the pins as the commands | Read like this before. The start now also compares the waits that both places measure |
| 9.1 | A reset of the block resets the PHY. What is on its way is dropped, and the pins fall at once | Nothing to change. New parts reset the block while commands, data slots and a line are under way |
| 2.4, 9.3 | The outputs at the PHY interface are valid from the middle of the cycle to its end | `dfi_mon` reads at the end. In `ddr_mon` the values now settle in the middle in half of the cycles |
| 5.3 | Software may write a mode register again before step 6 | Changed. The checker had reported the second write, compared each value, and counted TDLLK from every write to MR0 |

## Tests

The benches are in `tests/sims/ddr/`, and `tests/sims/sims_ddr_rules.py` registers them. The driver `slot_driver.sv` is written for these tests and sends the same slots to both places. Each part of a bench says in the log which reports must come. The judge compares them by name, place and number, so a report too many fails as well as a missing one. It also sees that each rule is broken at least once in each place where it is looked at.

| Simulation | What it does | Result with seed 1 |
| --- | --- | --- |
| `ddr_mon` | Random slots, also with X, through both monitors, compared with what was driven. The numbers of section 5.3 against the text of the specification | Pass, 172,983 comparisons |
| `ddr_rules_limits` | Each minimum at its limit and one clock below, alone, in all four phases, inside a group and between groups, for DDR4-1600, DDR4-2400 and 3 random settings of section 4.3 | Pass, 3,044 checks in 1,524 parts, 1,524 reports, all wanted |
| `ddr_rules_state` | Codes, X, the state of the banks, data slots and lines | Pass, 400 parts, 496 reports, all wanted |
| `ddr_rules_start` | The start, each wait at its limit and one below | Pass, 241 parts, 389 reports, all wanted |
| `ddr_rules_refresh` | Both kinds of refresh limits at the limit and one above, across disable and enable | Pass, 152 parts, 98 reports, all wanted |
| `ddr_rules_random` | Legal streams of a generator that knows the limits by itself and sends as early as they allow, then streams with single violations | Pass, 21,636 commands. 12 legal streams without a report, and 10 with 786 violations, each reported once in each place |
| `ddr_rules_full_1600`, `ddr_rules_full_2400`, `ddr_rules_full_refresh` | The waits of 200 us and 500 us, and the interval of 7.8 us, at full length | Pass, 1, 1 and 4 parts |

In the legal streams for DDR4-1600 and DDR4-2400 each of the 19 rules of section 5.7 is met exactly in both places, and no rule reports. These streams have a TREFI of 300 cycles, so that refreshes are frequent. Two more have the real interval.

The first six also pass with other seeds: 2 to 5, and the random streams with 2 to 8. The full length was run with seed 1 alone.

The seeds found two faults of the random bench, both corrected:

- In 3 streams the checker reported REF_DRAIN and the generator did not expect it. The generator had sent a READ after the disable and after the end of an interval, without paying for this interval. By 5.1#5 the refresh goes on until then, so the checker was right. The generator now also serves some commands after the disable.
- One DEV_GAP came between two parts, where the bench did not look: it had shortened the interval of the device while the DRAM still kept data. The DRAM is now reset first, and the driver complains about each report between two parts.

## Planted bugs

`python3 scripts/mutate.py --out work/mutants` finds all 19 of them:

| Patch | Bug | Found by |
| --- | --- | --- |
| `ddr_rules_minimum_le` | A distance that meets its limit exactly is reported | `ddr_rules_random` |
| `ddr_rules_mode_first` | Of two writes to a mode register the first value holds | `ddr_rules_start` |
| `ddr_rules_never_refreshed` | A block that sends no REFRESH at all is not reported for the gap | `ddr_rules_refresh` |
| `ddr_rules_pkg_zqcl` | ZQCL is decoded without A10 | `ddr_mon` |
| `ddr_rules_prea_bank` | PRECHARGE of all banks forgets bank 7 | `ddr_rules_limits` |
| `ddr_rules_read_slots` | The data slots of a READ are expected after CWL | `ddr_rules_state` |
| `ddr_rules_reset_pulse` | A reset while CK stands still is missed | `ddr_rules_start` |
| `ddr_rules_reset_slots` | A reset keeps the data slots that are still to come | `ddr_rules_start` |
| `ddr_rules_tccd_group` | A READ after a READ of the other group is held to the limit inside a group | `ddr_rules_random` |
| `ddr_rules_tdllk_any` | Every write to MR0 starts TDLLK again, also one that does not reset the DLL | `ddr_rules_start` |
| `ddr_rules_tfaw_three` | TFAW is measured from the third ACTIVATE before, not from the fourth | `ddr_rules_limits` |
| `ddr_rules_trc_refresh` | The wait from an ACTIVATE to a REFRESH looks at bank 0 alone | `ddr_rules_limits` |
| `ddr_rules_trfc_changed` | TRFC is taken when the next command comes, so a register written meanwhile changes it | `ddr_rules_limits` |
| `ddr_rules_twtr_burst` | The wait from a WRITE to a READ begins at the first data slot, not after the last | `ddr_rules_limits` |
| `ddr_rules_unused_row` | Any command after the PRECHARGE of an unused row excuses it, not a REFRESH alone | `ddr_rules_state` |
| `ddr_rules_window` | 17 refreshes in two intervals are accepted | `ddr_rules_refresh` |
| `dfi_mon_phase` | The slot number of a command at the PHY interface has no phase | `ddr_mon` |
| `pin_mon_cke` | The monitor of the pins decodes commands while CKE is 0 | `ddr_mon` |
| `pin_mon_edge` | The monitor of the pins samples at the falling edge of CK_t | `ddr_mon` |

## Questions to the specification

The reading that the checker takes comes first.

| Clause | Question |
| --- | --- |
| 5.7#22, 5.1#8 | A limit other than TRFC changes while the block is idle. Does the next command obey the new value, or the one at the time of the first command? |
| 5.7#9, 5.7#21 | Does a PRECHARGE of one closed bank start TRP, or does it count for nothing, as with PRECHARGE of all banks? |
| 5.7 | No distance is given from ACTIVATE or PRECHARGE to MRS or ZQCL. The checker checks none. Is one missing? |
| 5.8#2 | May the REFRESH of an interval stand at the earliest in the cycle that begins with the edge that ends it, or already in the cycle before? |
| 5.8#10 | Do the limits of the device count from the first ACTIVATE after the reset, or from the end of the start? |
| 5.8#10 | Is the 17th REFRESH exactly 2 × tREFI after the first allowed, or not? |
| 5.8#10 | How many refreshes ahead of time count for later ones? The text gives no number. The setting `ahead` has 8 |
| 5.8#10, 5.8#2 | The gap of less than 9 intervals is a few cycles stricter than a debt below 9, since a refresh may be retired up to 3 cycles before its REFRESH. The checker takes both as they are written. Is this meant? |
| 5.6#6 | An unused row is closed, and a READ to another bank comes before the REFRESH. The item CMD-03 forbids it, and the checker reports it. The clause can be read as allowing it |
| 5.1#6 | When does the debt stop growing after a disable? The checker accepts each moment until the block is idle |
| 5.3#2 | Is CK stable up to the edge that sees CKE at 1, or up to the change of CKE between two edges? |
| 5.3 | A later write to MR0 does not reset the DLL. Is this value right, although it differs from the table in bit 8, or does it have to be the value of the table? |
| 5.3 | Is a write to a mode register after step 6 and before the enable allowed as well? The clarified clause speaks of the time before step 6 alone. The checker does not report it |
| 5.3#17 | Does TDLLK hold for every command but MRS and ZQCL and for the enable, or for READ alone? |

## What this session has seen

The context of this session was once replaced by a summary. For the time before it, this list relies on that summary and may miss a file. The full transcript lies outside the copy and was not opened.

Shown at the start, without being asked for, from the original repository:

- its CLAUDE.md, AGENTS.md and HANDOFF.md, and the global instructions of the user, which are about a command line tool. HANDOFF.md sums up D2: the number of files, formal targets and planted bugs, one fault of the design that could keep read bursts waiting for ever, 17 weak checks, the names `mc_errlog`, `mc_stats` and `mc_sched_reset`, and that every limit of section 7.2 holds;
- the state of git there, with the first lines of the last five commits. They are about the interfaces and about the models of the PHY and of the DRAM with their benches. One says that most reads of the bench of the PHY find written lines;
- the lists of the tools and skills on offer. Later, messages of the system named two other running sessions, for the models of D4 and for the environment, driver and scoreboard of D5. A memory was on offer. No content of it was shown, and as far as this session knows, none was read.

Opened in the copy:

- the specification `vplan/spec.txt`, the items, `tb/ddr/ddr_pkg.sv`, `dfi_if.sv` and `ddr4_if.sv`;
- of the scripts, `scripts/mutate.py`, `tools/local_ci.py`, `tools/check_docs.py`, `tests/test_mutate.py`, and in `tests/sims/` `harness.py`, `run.py`, `sims_common.py` and `sims_ddr_mc.py`. The last one names the simulations of the RTL, whose files the copy does not have;
- the first lines of `docs/notes/d0-trials.md` and of `m6-formal.md`, `docs/strategy/blocks.toml`, and lines of other documents that a search found. The rules of the work also name the plan, `docs/notes/tool-gaps.md` and `tb/agents/axi4_mem/` to read. Whether and how far they were read, the summary does not say.

Outside the copy:

- the file with the rules of this work was read;
- kirimasim 0.7.4, Python and the usual tools of the shell, such as git and patch, were run. The checks of the repository may have started tools of `KIRIMA_TOOLS`;
- as far as this session knows, nothing else was opened: not the original repository, not the copy of the other session, not the RTL, its record or its review, nothing on the web, and no source of another controller, model or checker. What the model behind this session has learned in its training cannot be listed.

## Not confirmed

| What | How to check it |
| --- | --- |
| The checker with the RTL and with the models of the PHY and of the DRAM | Connect it in the bench of D4 or D5 and run it |
| Use from UVM. A plain class reads the streams in `ddr_mon` | The first UVM monitor of D5 |
| Data and strobes at the pins, the deadlines of 40 cycles and the urgency of section 5.8, CL and CWL of the registers against the mode registers | These parts do not check them. The model of the DRAM, the scoreboard or properties have to |
| Mode values for other settings than the two of section 5.3 | Give them in `cfg.mode`, or switch them off in `cfg.mode_on` |
| The planted bugs against the unit test `test_every_mutant_changes_its_block_and_has_a_check`. It fails for all 19, because it knows only the blocks of `docs/strategy/blocks.toml`, which are RTL. The test and the list are shared, so this session has not changed them | The maintainer or the coordinating session decides how a planted bug names a part of the bench. Then run `python3 tools/local_ci.py --only tests` |
| The simulations `apb`, `axi4_mem`, `irq`, `new_agent` and `reuse`, and the checks that need UVM. The copy has no UVM library | Run `python3 tools/local_ci.py` in the full repository |
| The answers to the questions above | The maintainer |
