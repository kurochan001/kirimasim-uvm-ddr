# D1: where the numbers of the specification come from

[日本語](d1-sources.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-27 · The maintainer compared these numbers with the two documents on this day, before the approval of the [specification](../dut/ddr_mc_spec.docx), and found no difference. The tables of section 5.3 have not changed since. The table "Where to look" and the text below the tables of the limits grew later that day, and no person has compared these additions.

## The two documents

| | Document | Link |
| --- | --- | --- |
| [1] | Samsung K4A8G165WC, 8Gb C-die DDR4 SDRAM x16, Rev. 1.5, April 2017 | [PDF of the manufacturer](https://download.semiconductor.samsung.com/resources/user-manual/x16%20only_8G_C_DDR4_Samsung_Spec_Rev1.5_Apr.17.pdf) |
| [2] | Samsung DDR4 SDRAM Device Operations, Rev. 1.1, October 2014 | [PDF of the manufacturer](https://download.semiconductor.samsung.com/resources/device-operation-timing-diagram/DDR4_Device_Operations_Rev11_Oct_14-0.pdf) |

An AI assistant has read them, with a tool that answers questions about a page. The tool can take the wrong row of a table: on 2026-12-27 it gave the code of another latency for CL 17 once, and a reading of both copies of the table, row by row, then confirmed the value of the specification. So after a change, compare each number, not a sample.

## Where to look

| Part of the specification | Where |
| --- | --- |
| Section 2.4, command codes | [2], Table 24, especially note 4. V requires 0 or 1 even when the device ignores the value. X allows an undefined level. A10 selects long or short calibration, with 1 for ZQCL |
| Section 2.4, data and mask pins | [1], sections 3.1 and 4. The PHY inverts each active-high mask bit to drive DML_n or DMU_n. A low pin masks the byte on either edge of its own strobe, DQSL or DQSU |
| Section 5.3, start and command order | [2], section 1.3.1 and Figure 1, and [1], Table 53 (tCKSRX). CK must be stable for at least max(10 ns, 5 tCK) before CKE rises. Use DES at that edge and in unused slots. Keep CKE high and ODT static through both waits, tDLLK from MR0 and tZQinit from ZQCL |
| Section 5.3, TXPR, TMRD, TMOD, TZQINIT, TDLLK | [1], Table 53 |
| Section 5.3, MR0 to MR6 | [2], section 1.5. Tables 2 and 3 have MR0, Table 7 the write latency, Table 14 TCCD_L |
| Section 5.3, CL, CWL, TRCD, TRP, TRAS, TRC | [1], the speed bins: Table 31 for 11-11-11, Table 34 for 17-17-17 |
| Section 5.3, TRTP, TWR, TRRD, TFAW, TCCD_L, TWTR | [1], Table 53. A row of this DRAM has 1024 columns of 16 bits, which is 2 KB, so the lines of the table for 2 KB count |
| Section 5.3, TRFC and TREFI | [1], Table 53 (tRFC1 for 8 Gbit) and Tables 5 and 52. Both examples assume a case temperature from 0 to 85 °C. Above 85 °C through 95 °C the average interval falls to 3.9 µs |
| Sections 5.7 and 5.8, ACTIVATE | [1], Tables 31 and 34. tRC applies before another ACTIVATE of the same bank and before REFRESH. The bank must see PRECHARGE within tRAS(max) of 9 × tREFI |
| Section 5.7, READ to WRITE and WRITE to READ | [2], Figure 78 and Table 61, with tWTR from [1], Table 53. The heading of Table 61 omits DDR4-2400. The project applies the same BL8 formulas at this speed |
| Section 5.8, refresh at 1× | [2], section 2.26 and Figures 137 and 138. All banks must be idle after tRP. At most 8 refreshes may be postponed, the gap is at most 9 × tREFI and any window of 2 × tREFI holds at most 16 refreshes. The controller limits POSTPONE to 7 to leave time to close the banks |

## How the clocks were calculated

The rule is that of section 14.5 of [1]: divide the limit by the DRAM clock, subtract 0.025, and round up. The DRAM clock is 1.25 ns for DDR4-1600 and 0.833 ns for DDR4-2400. Where a limit also has a smallest number of clocks, the larger of the two counts.

| Field | Limit for DDR4-1600 | Clocks | Limit for DDR4-2400 | Clocks |
| --- | --- | --- | --- | --- |
| TRCD, TRP | 13.75 ns | 11 | 14.16 ns | 17 |
| TRAS | 35 ns | 28 | 32 ns | 39 |
| TRC | 48.75 ns | 39 | 46.16 ns | 56 |
| TRTP | 7.5 ns, 4 clocks | 6 | 7.5 ns, 4 clocks | 9 |
| TWR | 15 ns | 12 | 15 ns | 18 |
| TRFC | 350 ns | 280 | 350 ns | 421 |
| TRRD_S | 6 ns, 4 clocks | 5 | 5.3 ns, 4 clocks | 7 |
| TRRD_L | 7.5 ns, 4 clocks | 6 | 6.4 ns, 4 clocks | 8 |
| TFAW | 35 ns, 28 clocks | 28 | 30 ns, 28 clocks | 36 |
| TCCD_L | 6.25 ns, 5 clocks | 5 | 5 ns, 5 clocks | 6 |
| TWTR_S | 2.5 ns, 2 clocks | 2 | 2.5 ns, 2 clocks | 3 |
| TWTR_L | 7.5 ns, 4 clocks | 6 | 7.5 ns, 4 clocks | 9 |
| TXPR | 350 ns + 10 ns, 5 clocks | 288 | 350 ns + 10 ns, 5 clocks | 433 |
| TMOD | 15 ns, 24 clocks | 24 | 15 ns, 24 clocks | 24 |

With BL8 and a one-clock write preamble, TRTW is CL − CWL + 4 + 1 + 1, giving 8 and 11 DRAM clocks. For WRITE to READ, add TWTR_L to CWL + 4 within a group and TWTR_S across groups. This gives 19 and 15 clocks at DDR4-1600 and 25 and 19 at DDR4-2400, respectively.

The average tREFI of 7.8 µs gives `floor(7800 ns / (4 × tCK))`, or 1560 and 2340 cycles of `clk`. Count refreshes at the pins across changes of control between software and hardware. A shorter timer in a test changes when the controller accrues debt. The limits of the device still use its own tREFI.

## From DRAM clocks to software waits

Section 5.2 of the specification defines `SW_CMD.WAIT` in cycles of `clk`. Two commands of software in phase 0 are at least `4 × (WAIT + 1)` DRAM clocks apart. For a minimum of N DRAM clocks, `WAIT + 1 ≥ ceil(N / 4)` suffices. Programming `ceil(N / 4)` in WAIT leaves an extra cycle, giving 2 for TMRD, 6 for TMOD and 256 for TZQINIT. For the waits on RESET_n and CKE, measure from the pin transitions and round up to whole cycles, allowing for the delay of PINS writes.

`TIM0` to `TIM3`, `LAT` and `REFRESH` have the values for DDR4-1600 after a reset ([registers](../dut/registers.md)).
