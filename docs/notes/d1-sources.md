# D1: where the numbers of the specification come from

[日本語](d1-sources.ja.md) · This English text is the main version; where the two differ, this text holds.

2026-12-27 · The maintainer compared these numbers with the two documents on this day, before the approval of the [specification](../dut/ddr_mc_spec.docx), and found no difference.

## The two documents

| | Document | Link |
| --- | --- | --- |
| [1] | Samsung K4A8G165WC, 8Gb C-die DDR4 SDRAM x16, Rev. 1.5, April 2017 | [PDF of the manufacturer](https://download.semiconductor.samsung.com/resources/user-manual/x16%20only_8G_C_DDR4_Samsung_Spec_Rev1.5_Apr.17.pdf) |
| [2] | Samsung DDR4 SDRAM Device Operations, Rev. 1.1, October 2014 | [PDF of the manufacturer](https://download.semiconductor.samsung.com/resources/device-operation-timing-diagram/DDR4_Device_Operations_Rev11_Oct_14-0.pdf) |

An AI assistant has read them, with a tool that answers questions about a page. The tool can take the wrong row of a table: on 2026-12-27 it gave the code of another latency for CL 17 once, and a reading of both copies of the table, row by row, then confirmed the value of the specification. So after a change, compare each number, not a sample.

## Where to look

| Part of the specification | Where |
| --- | --- |
| Section 2.4, codes of the commands | [2], Table 24 |
| Section 5.3, steps of the start and their order | [2], section 1.3.1 |
| Section 5.3, TXPR, TMRD, TMOD, TZQINIT, TDLLK | [1], Table 53 |
| Section 5.3, MR0 to MR6 | [2], section 1.5. Tables 2 and 3 have MR0, Table 7 the write latency, Table 14 TCCD_L |
| Section 5.3, CL, CWL, TRCD, TRP, TRAS, TRC | [1], the speed bins: Table 31 for 11-11-11, Table 34 for 17-17-17 |
| Section 5.3, TRTP, TWR, TRRD, TFAW, TCCD_L, TWTR | [1], Table 53. A row of this DRAM has 1024 columns of 16 bits, which is 2 KB, so the lines of the table for 2 KB count |
| Section 5.3, TRFC and TREFI | [1], tRFC1 for 8 Gbit near the end of Table 53, and Table 52 for up to 85 °C |
| Section 5.7, READ to WRITE and WRITE to READ | [2], Table 61 |
| Section 5.8, at most 8 postponed refreshes, 9 intervals, closed banks | [2], section 2.26 |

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
| TXPR | TRFC + 10 ns, 5 clocks | 288 | TRFC + 10 ns, 5 clocks | 433 |
| TMOD | 15 ns, 24 clocks | 24 | 15 ns, 24 clocks | 24 |

TREFI is 7.8 µs. It is rounded down, to whole cycles of `clk`: 1560 and 2340. TRTW is CL - CWL + 6: half a burst, one clock, and a preamble of one clock.

`TIM0` to `TIM3`, `LAT` and `REFRESH` have the values for DDR4-1600 after a reset ([registers](../dut/registers.md)).
