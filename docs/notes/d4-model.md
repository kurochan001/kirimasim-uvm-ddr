# D4: the models of the PHY and of the DRAM

[日本語](d4-model.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-28 · Written from the specification by a session that has seen neither the RTL nor `ddr_rules`. Nobody has reviewed it.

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
| `PHY_LATE` | The interface changed in the second half of a cycle |
| `PHY_CLOCK`, `PHY_SETTING` | The period of clk changed, or a delay is out of range |

A wrong latency shows as wrong data and, at the ends of a row of bursts, as `PHY_STROBE` or `DRAM_DATA`. The models check no limit of time: that includes the waits of the start, the time that CK has to be stable, and the number of refreshes. Content does not fade without refresh.

## Choices

- Unwritten bytes are X. Section 9.1 excepts exactly these bytes from being known, and X equals no value that somebody has written, so a comparison with `===` finds them.
- The DRAM answers a READ only after all seven mode registers, the reset of the DLL and ZQCL. Before that READ and WRITE have no effect. After a wrong order alone it works.
- X comes on DQ, with strobes, where the model cannot know: a closed bank, a bank with two ACTIVATEs, a line whose WRITE is still under way, two lines at one time.
- The model also has what it needs to obey the registers beyond section 5.3: bursts of 4, the choice by A12, additive latency, the mask off, the outputs off. Everything else that changes what happens at the pins is a `DRAM_MODE`. Electrical settings, such as the termination, have no effect and no report.
- A mode register may be written again, and its last value holds. The order counts for the first writes, and one write of MR0 has to reset the DLL. A setting that the model does not have is reported when it is written, also when a later write takes it back. After that write the model works.
- The PHY reads the interface in the middle of a cycle. A line could not go back after one cycle otherwise, because its last data is then still in the DRAM. So the outputs of the block have to be stable in the second half of the cycle.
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
| `ddr_dram_reports` | 98 parts, nearly all with one mistake each | Pass: the announced labels alone, and in the right number |
| `ddr_phy` | All 90 pairs with CWL up to CL and 50 bursts for each, the delays 1, 2, 7, 16 and a changing one, 40 resets with traffic under way | Pass, 1,836,037 checks, 2,993 lines |
| `ddr_phy_2400` | The same with clk at 3.332 ns, and 20 pairs at 3.333 ns, where a DRAM clock is no whole number of ps | Pass, 2,112,387 and 725,312 checks |
| `ddr_phy_reports` | 85 parts at each speed: a controller with wrong latencies, without a mask, without a mode register, and a wrong interface | Pass |

`ddr_phy` takes about 6 s of CPU time and 21 MB.

The latency test of D4 is a part of `ddr_phy_reports`. For CL 10 to 23, with CWL values from 9 to 18, the controller is one clock too long and one clock too short, first in CL and then in CWL. In each of these 56 cases at each speed all 24 lines came back wrong. With a wrong CWL none was stored right, and with a wrong CL all were. With the right latencies all were right.

Four more seeds of `ddr_dram`, `ddr_phy` and `ddr_phy_2400` each had no error. Two runs of `ddr_dram` and of a shorter `ddr_phy` with `--race-seed` had none either.

## Planted bugs

`python3 scripts/mutate.py --out work/<new directory>` finds all 16: 5 in the PHY and 11 in the DRAM. The unit test of the mutants wanted each block in `docs/strategy/blocks.toml`, which lists the design alone. It now also takes `tb/ddr/<block>.sv`.

## Answers to the questions

The maintainer answered the four questions of this record on 2026-12-28, each in the way in which the models had read the text.

| Clause | Answer | In the models |
| --- | --- | --- |
| 2.4#3 | phy_reset_n and phy_cke take the same delay as commands and write data, with phase 0 of their cycle | No change |
| 9.1#2 | Slots on their way are dropped at a reset of the block, and the pins take the values of section 3 at once | No change |
| 2.4, 9.3#2 | The outputs of the PHY interface have their values at the latest in the middle of the cycle, and the PHY may use them from there on | No change |
| 5.3#7 | Before step 6 software may write a mode register again. The first writes keep the order of the table, TMRD and TMOD hold after each write, TDLLK counts from the last write to MR0 that resets the DLL, and the last value holds | Corrected in two places, see below |

A second write already changed CL and CWL. Two other cases were wrong: the model reported an MR0 without the reset of the DLL at once, although a second one could still bring it, and a setting that it does not have kept it silent after a second write had taken the setting back. `ddr_dram` now writes each register twice in 24 starts, and the model of before fails there. The waits of this answer are the work of `ddr_rules`.

## What this session has seen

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
| From general knowledge, not compared with a document: the codes of CL but for 11 and 17, of CWL but for 9 and 12, of the write recovery but for 12 and 18, and of TCCD_L but for 5 and 6 | Compare `cl_of`, `cwl_of`, `wr_of` and the case of MR6 in `ddr_dram.sv` with section 1.5 of document [2] of the [sources](d1-sources.md). Both benches have the codes of CL and CWL a second time |
| From general knowledge too: the bits of `FOREIGN` in `ddr_dram.sv`, and the places of the burst length, the additive latency and the switch for the outputs | The same section. The values of section 5.3 use none of them but the burst length 0 |
| From general knowledge too: the preamble of the strobes at 0 for one clock, half a clock at 0 after the data, read strobes at the edges of the data and write strobes in its middle | The timing figures for READ and WRITE in [2] |
| The models with the RTL, and with `ddr_rules` at the pins | D5 |
| A DRAM whose strobes do not stand exactly at the edges of CK. By its construction the PHY takes strobes that are late by less than a quarter of a clock, and nothing has tried it | D7, or a delay in the strobes of `ddr_dram` |
| What `--race-check=3` of kirimasim says: one warning for each bench, about the order in which two processes wake at time 0. The runs passed, and nobody has followed it up | Read the guide of kirimasim about this option |
| Linux, and a run in CI | Push, when the maintainer says so |
