# Registers of ddr_mc

[日本語](registers.ja.md) · This English text is the main version; where the two differ, this text holds.

Generated from `rtl/regs/ddr_mc_regs.toml` by `scripts/gen_regs.py`. Do not edit. The specification has the meaning and the behaviour.

## Registers and fields

| Offset | Register | Field | Bits | Access | Reset | Description |
| --- | --- | --- | --- | --- | --- | --- |
| 0x000 | ID | DEVICE | 31:16 | RO | 0xDD40 | Identifies the block. |
| 0x000 | ID | MAJOR | 15:8 | RO | 0x1 | Major version of the specification. |
| 0x000 | ID | MINOR | 7:0 | RO | 0x0 | Minor version of the specification. |
| 0x004 | CTRL | ENABLE | 0 | RW | 0x0 | 1 lets the block take bursts and refresh the DRAM. Software sets it after the start of the DRAM. |
| 0x008 | STATUS | BUSY | 0 | RO | 0x0 | 1 while the block has work, as section 5.1 defines. |
| 0x008 | STATUS | REF_DEBT | 7:4 | RO | 0x0 | Number of refreshes that are due and not sent yet, 0 to 9. |
| 0x00C | PINS | RESET_N | 0 | RW | 0x0 | The value of phy_reset_n. 0 holds the DRAM in reset. |
| 0x00C | PINS | CKE | 1 | RW | 0x0 | The value of phy_cke, the clock enable of the DRAM. |
| 0x010 | SW_CMD | A | 13:0 | WO | - | The bits 13 to 0 of phy_a in the command. |
| 0x010 | SW_CMD | BA | 15:14 | WO | - | The bank address in the command. |
| 0x010 | SW_CMD | BG | 16 | WO | - | The bank group in the command. |
| 0x010 | SW_CMD | OP | 18:17 | WO | - | 0 is MRS, 1 is REFRESH, 2 is PRECHARGE, 3 is ZQCL. |
| 0x010 | SW_CMD | WAIT | 31:20 | WO | - | Cycles after the command in which STATUS.BUSY stays 1. |
| 0x014 | SCHED | MAX_PASS | 7:0 | RW | 0x10 | How many later requests may go before a request. 0 keeps the order. |
| 0x018 | MAP | MODE | 1:0 | RW | 0x1 | The address map, as section 5.4 defines. |
| 0x018 | MAP | ROWS | 5:4 | RW | 0x2 | Row address bits of the DRAM: 0 is 14, 1 is 15, 2 is 16. |
| 0x01C | REFRESH | TREFI | 12:0 | RW | 0x618 | Cycles of clk per refresh due. |
| 0x01C | REFRESH | POSTPONE | 18:16 | RW | 0x7 | Refreshes that may stay due while requests wait. |
| 0x020 | TIM0 | TRCD | 4:0 | RW | 0xB | ACTIVATE to READ or WRITE, same bank. |
| 0x020 | TIM0 | TRP | 12:8 | RW | 0xB | PRECHARGE to ACTIVATE, same bank, and to REFRESH. |
| 0x020 | TIM0 | TRAS | 21:16 | RW | 0x1C | ACTIVATE to PRECHARGE, same bank. |
| 0x020 | TIM0 | TRTP | 27:24 | RW | 0x6 | READ to PRECHARGE, same bank. |
| 0x024 | TIM1 | TRC | 6:0 | RW | 0x27 | ACTIVATE to ACTIVATE in the same bank or to REFRESH. |
| 0x024 | TIM1 | TWR | 12:8 | RW | 0xC | End of the write data to PRECHARGE, same bank. |
| 0x024 | TIM1 | TRFC | 25:16 | RW | 0x118 | REFRESH to the next command. |
| 0x028 | TIM2 | TRRD_S | 3:0 | RW | 0x5 | ACTIVATE to ACTIVATE, other bank group. |
| 0x028 | TIM2 | TRRD_L | 7:4 | RW | 0x6 | ACTIVATE to ACTIVATE, other bank of the same group. |
| 0x028 | TIM2 | TFAW | 13:8 | RW | 0x1C | An ACTIVATE to the fourth one after it. |
| 0x028 | TIM2 | TCCD_L | 19:16 | RW | 0x5 | READ to READ and WRITE to WRITE, same bank group. |
| 0x02C | TIM3 | TWTR_S | 3:0 | RW | 0x2 | End of the write data to READ, other bank group. |
| 0x02C | TIM3 | TWTR_L | 7:4 | RW | 0x6 | End of the write data to READ, same bank group. |
| 0x02C | TIM3 | TRTW | 12:8 | RW | 0x8 | READ to WRITE, any bank. |
| 0x030 | LAT | CL | 4:0 | RW | 0xB | Read latency: READ to its first data, in clocks of the DRAM. |
| 0x030 | LAT | CWL | 12:8 | RW | 0x9 | Write latency: WRITE to its first data, in clocks of the DRAM. |
| 0x040 | INT_STATUS | AXI_ERR | 0 | W1C | 0x0 | The block refused an AXI burst. |
| 0x040 | INT_STATUS | REF_LATE | 1 | W1C | 0x0 | Nine refreshes were due at one time. |
| 0x040 | INT_STATUS | IDLE | 2 | W1C | 0x0 | STATUS.BUSY went from 1 to 0 while CTRL.ENABLE was 0. |
| 0x044 | INT_ENABLE | AXI_ERR | 0 | RW | 0x0 | Lets INT_STATUS.AXI_ERR raise irq. |
| 0x044 | INT_ENABLE | REF_LATE | 1 | RW | 0x0 | Lets INT_STATUS.REF_LATE raise irq. |
| 0x044 | INT_ENABLE | IDLE | 2 | RW | 0x0 | Lets INT_STATUS.IDLE raise irq. |
| 0x048 | ERR_INFO | VALID | 0 | W1C | 0x0 | The error log holds an error. |
| 0x048 | ERR_INFO | OVERFLOW | 1 | W1C | 0x0 | Another error came while VALID was 1. |
| 0x048 | ERR_INFO | WRITE | 4 | RO | 0x0 | 1 is a write burst, 0 a read burst. |
| 0x048 | ERR_INFO | RESP | 9:8 | RO | 0x0 | The AXI response: 2 is SLVERR, 3 is DECERR. |
| 0x048 | ERR_INFO | ID | 15:12 | RO | 0x0 | The AXI ID of the burst. |
| 0x04C | ERR_ADDR | ADDR | 31:0 | RO | 0x0 | Address of the burst that had the error. |
| 0x050 | STAT_RD | COUNT | 31:0 | RO | 0x0 | READ commands sent. |
| 0x054 | STAT_WR | COUNT | 31:0 | RO | 0x0 | WRITE commands sent. |
| 0x058 | STAT_ACT | COUNT | 31:0 | RO | 0x0 | ACTIVATE commands sent. |
| 0x05C | STAT_REF | COUNT | 31:0 | RO | 0x0 | REFRESH commands sent, those of software included. |
| 0x060 | STAT_CYCLES | COUNT | 31:0 | RO | 0x0 | Cycles in which STATUS.BUSY was 1. |
| 0x064 | STAT_CLEAR | CLEAR | 0 | WO | - | Writing 1 sets the five statistics registers to 0. |

## Limits on writes

A write outside these limits completes with PSLVERR and changes nothing.

| Field | Values | When |
| --- | --- | --- |
| CTRL.ENABLE | Any | A change from 0 to 1: while CTRL.ENABLE and STATUS.BUSY are 0 |
| PINS.RESET_N | Any | While CTRL.ENABLE and STATUS.BUSY are 0 |
| PINS.CKE | Any | While CTRL.ENABLE and STATUS.BUSY are 0 |
| SW_CMD.A | Any | While CTRL.ENABLE and STATUS.BUSY are 0 |
| SW_CMD.BA | Any | While CTRL.ENABLE and STATUS.BUSY are 0 |
| SW_CMD.BG | Any | While CTRL.ENABLE and STATUS.BUSY are 0 |
| SW_CMD.OP | Any | While CTRL.ENABLE and STATUS.BUSY are 0 |
| SW_CMD.WAIT | Any | While CTRL.ENABLE and STATUS.BUSY are 0 |
| SCHED.MAX_PASS | Any | While CTRL.ENABLE and STATUS.BUSY are 0 |
| MAP.MODE | 0 to 2 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| MAP.ROWS | 0 to 2 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| REFRESH.TREFI | 64 to 8191 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| REFRESH.POSTPONE | Any | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM0.TRCD | 4 to 31 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM0.TRP | 4 to 31 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM0.TRAS | 16 to 63 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM0.TRTP | 4 to 15 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM1.TRC | 20 to 127 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM1.TWR | 8 to 31 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM1.TRFC | 64 to 1023 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM2.TRRD_S | 4 to 15 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM2.TRRD_L | 4 to 15 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM2.TFAW | 16 to 63 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM2.TCCD_L | 4 to 15 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM3.TWTR_S | 1 to 15 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM3.TWTR_L | 1 to 15 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| TIM3.TRTW | 4 to 31 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| LAT.CL | 9 to 24 | While CTRL.ENABLE and STATUS.BUSY are 0 |
| LAT.CWL | 9 to 20 | While CTRL.ENABLE and STATUS.BUSY are 0 |
