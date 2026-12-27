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
| `DRAM_MODE` | A setting that the model does not have |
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
- A second MRS to the same register is no mistake.
- The PHY reads the interface in the middle of a cycle. A line could not go back after one cycle otherwise, because its last data is then still in the DRAM. So the outputs of the block have to be stable in the second half of the cycle.
- CK rises for a slot 3 DRAM clocks after the slot begins. Commands, write data, RESET_n and CKE have this same delay.
- All edges of the pins are counted from the last edge of clk, so rounding to 1 ps does not add up.
- Without a line phy_rddata is X. Outside write data DM_n is 1.
- The PHY takes read data in the slots with phy_rddata_en alone. A PHY that waits for the first strobe would hide a wrong read latency.

## What was run

On macOS arm64, on a machine with much other work, so the CPU time counts and not the elapsed time.

| Simulation | Content | Result |
| --- | --- | --- |
| `ddr_dram` | All 128 pairs of CL 9 to 24 and the 8 values of CWL, each address bit, masks, the back door, bursts of 4, resets | Pass, 308,811 checks |
| `ddr_dram_2400` | The same with a clock of 0.833 ns | Pass, 308,703 checks |
| `ddr_dram_reports` | 95 parts, nearly all with one mistake each | Pass: the announced labels alone, and in the right number |
| `ddr_phy` | All 90 pairs with CWL up to CL and 50 bursts for each, the delays 1, 2, 7, 16 and a changing one, 40 resets with traffic under way | Pass, 1,836,037 checks, 2,993 lines |
| `ddr_phy_2400` | The same with clk at 3.332 ns, and 20 pairs at 3.333 ns, where a DRAM clock is no whole number of ps | Pass, 2,112,387 and 725,312 checks |
| `ddr_phy_reports` | 85 parts at each speed: a controller with wrong latencies, without a mask, without a mode register, and a wrong interface | Pass |

`ddr_phy` takes about 6 s of CPU time and 21 MB.

The latency test of D4 is a part of `ddr_phy_reports`. For CL 10 to 23, with CWL values from 9 to 18, the controller is one clock too long and one clock too short, first in CL and then in CWL. In each of these 56 cases at each speed all 24 lines came back wrong. With a wrong CWL none was stored right, and with a wrong CL all were. With the right latencies all were right.

Four more seeds of `ddr_dram`, `ddr_phy` and `ddr_phy_2400` each had no error. Two runs of `ddr_dram` and of a shorter `ddr_phy` with `--race-seed` had none either.

## Planted bugs

`python3 scripts/mutate.py --out work/<new directory>` finds all 15: 5 in the PHY and 10 in the DRAM. The unit test of the mutants wanted each block in `docs/strategy/blocks.toml`, which lists the design alone. It now also takes `tb/ddr/<block>.sv`.

## Questions to the specification

| Clause | Question | Reading of the models |
| --- | --- | --- |
| 2.4#3 | The PHY gives commands and write data the same delay. Does this hold for phy_reset_n and phy_cke, which have no phases? | Yes. They change with phase 0 of their cycle. The other reading is a delay of their own, and then the waits at the pins differ from those at the interface |
| 9.1#2 | A reset of the block resets the PHY. Do slots on their way still reach the pins? | No. The pins have their reset values from the edge on. The other reading lets up to 3 slots pass before RESET_n falls |
| 9.3#2 | May the PHY use the outputs of the block before the end of their cycle? A delay of 1 cycle needs it with data that comes over pins | Yes, from the middle of the cycle on. The other reading leaves a delay of 1 to a PHY without pins |
| 5.3#7 | Does "in this order" forbid a second MRS to a register during the start? | No. The model reports only a register that is missing or early |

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
