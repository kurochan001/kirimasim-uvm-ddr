# ddr_mc のレジスタ

[English](registers.md) · 英語版が正本です。違いがあるときは英語版に従います。

`rtl/regs/ddr_mc_regs.toml` から `scripts/gen_regs.py` が生成したファイルです。手で編集しません。意味と動作は仕様書に書いてあります。

## レジスタとフィールド

| オフセット | レジスタ | フィールド | ビット | アクセス | リセット値 | 説明 |
| --- | --- | --- | --- | --- | --- | --- |
| 0x000 | ID | DEVICE | 31:16 | RO | 0xDD40 | このブロックを表す値。 |
| 0x000 | ID | MAJOR | 15:8 | RO | 0x1 | 仕様のメジャー版。 |
| 0x000 | ID | MINOR | 7:0 | RO | 0x0 | 仕様のマイナー版。 |
| 0x004 | CTRL | ENABLE | 0 | RW | 0x0 | 1 のとき、ブロックはバーストを受け取り、DRAM をリフレッシュする。ソフトウェアは、DRAM の起動の後に 1 にする。 |
| 0x008 | STATUS | BUSY | 0 | RO | 0x0 | 5.1 節の定義で、ブロックに仕事がある間 1。 |
| 0x008 | STATUS | REF_DEBT | 7:4 | RO | 0x0 | 期限が来て、まだ送っていないリフレッシュの数。0 から 9。 |
| 0x00C | PINS | RESET_N | 0 | RW | 0x0 | phy_reset_n の値。0 は DRAM をリセットに保つ。 |
| 0x00C | PINS | CKE | 1 | RW | 0x0 | phy_cke の値。DRAM のクロックイネーブル。 |
| 0x010 | SW_CMD | A | 13:0 | WO | - | コマンドの phy_a のビット 13 から 0。 |
| 0x010 | SW_CMD | BA | 15:14 | WO | - | コマンドのバンクアドレス。 |
| 0x010 | SW_CMD | BG | 16 | WO | - | コマンドのバンクグループ。 |
| 0x010 | SW_CMD | OP | 18:17 | WO | - | 0 は MRS、1 は REFRESH、2 は PRECHARGE、3 は ZQCL。 |
| 0x010 | SW_CMD | WAIT | 31:20 | WO | - | コマンドの後に STATUS.BUSY が 1 のままになるサイクル数。 |
| 0x014 | SCHED | MAX_PASS | 7:0 | RW | 0x10 | ある要求より先に進める、後の要求の数の上限。0 は順番どおり。 |
| 0x018 | MAP | MODE | 1:0 | RW | 0x1 | アドレスマップ。5.4 節で定義する。 |
| 0x018 | MAP | ROWS | 5:4 | RW | 0x2 | DRAM の行アドレスのビット数。0 は 14、1 は 15、2 は 16。 |
| 0x01C | REFRESH | TREFI | 12:0 | RW | 0x618 | リフレッシュが 1 回必要になる周期。clk のサイクル数。 |
| 0x01C | REFRESH | POSTPONE | 18:16 | RW | 0x7 | 待っている要求がある間、期限が来ても送らずにおけるリフレッシュの数。 |
| 0x020 | TIM0 | TRCD | 4:0 | RW | 0xB | ACTIVATE から READ または WRITE まで。同じバンク。 |
| 0x020 | TIM0 | TRP | 12:8 | RW | 0xB | PRECHARGE から、同じバンクの ACTIVATE まで、または REFRESH まで。 |
| 0x020 | TIM0 | TRAS | 21:16 | RW | 0x1C | ACTIVATE から PRECHARGE まで。同じバンク。 |
| 0x020 | TIM0 | TRTP | 27:24 | RW | 0x6 | READ から PRECHARGE まで。同じバンク。 |
| 0x024 | TIM1 | TRC | 6:0 | RW | 0x27 | ACTIVATE から同じバンクの ACTIVATE または REFRESH まで。 |
| 0x024 | TIM1 | TWR | 12:8 | RW | 0xC | 書き込みデータの終わりから PRECHARGE まで。同じバンク。 |
| 0x024 | TIM1 | TRFC | 25:16 | RW | 0x118 | REFRESH から次のコマンドまで。 |
| 0x028 | TIM2 | TRRD_S | 3:0 | RW | 0x5 | ACTIVATE から ACTIVATE まで。別のバンクグループ。 |
| 0x028 | TIM2 | TRRD_L | 7:4 | RW | 0x6 | ACTIVATE から ACTIVATE まで。同じバンクグループの別のバンク。 |
| 0x028 | TIM2 | TFAW | 13:8 | RW | 0x1C | ある ACTIVATE から、4 つ後の ACTIVATE まで。 |
| 0x028 | TIM2 | TCCD_L | 19:16 | RW | 0x5 | READ から READ、WRITE から WRITE まで。同じバンクグループ。 |
| 0x02C | TIM3 | TWTR_S | 3:0 | RW | 0x2 | 書き込みデータの終わりから READ まで。別のバンクグループ。 |
| 0x02C | TIM3 | TWTR_L | 7:4 | RW | 0x6 | 書き込みデータの終わりから READ まで。同じバンクグループ。 |
| 0x02C | TIM3 | TRTW | 12:8 | RW | 0x8 | READ から WRITE まで。すべてのバンク。 |
| 0x030 | LAT | CL | 4:0 | RW | 0xB | 読み出しレイテンシ。READ から最初のデータまで。DRAM のクロック数。 |
| 0x030 | LAT | CWL | 12:8 | RW | 0x9 | 書き込みレイテンシ。WRITE から最初のデータまで。DRAM のクロック数。 |
| 0x040 | INT_STATUS | AXI_ERR | 0 | W1C | 0x0 | ブロックが AXI バーストを拒否した。 |
| 0x040 | INT_STATUS | REF_LATE | 1 | W1C | 0x0 | 期限が来たリフレッシュが、一度に 9 つたまった。 |
| 0x040 | INT_STATUS | IDLE | 2 | W1C | 0x0 | CTRL.ENABLE が 0 の間に、STATUS.BUSY が 1 から 0 になった。 |
| 0x044 | INT_ENABLE | AXI_ERR | 0 | RW | 0x0 | INT_STATUS.AXI_ERR で irq を 1 にする。 |
| 0x044 | INT_ENABLE | REF_LATE | 1 | RW | 0x0 | INT_STATUS.REF_LATE で irq を 1 にする。 |
| 0x044 | INT_ENABLE | IDLE | 2 | RW | 0x0 | INT_STATUS.IDLE で irq を 1 にする。 |
| 0x048 | ERR_INFO | VALID | 0 | W1C | 0x0 | エラーログにエラーがある。 |
| 0x048 | ERR_INFO | OVERFLOW | 1 | W1C | 0x0 | VALID が 1 の間に、別のエラーが起きた。 |
| 0x048 | ERR_INFO | WRITE | 4 | RO | 0x0 | 1 は書き込みバースト、0 は読み出しバースト。 |
| 0x048 | ERR_INFO | RESP | 9:8 | RO | 0x0 | AXI の応答。2 は SLVERR、3 は DECERR。 |
| 0x048 | ERR_INFO | ID | 15:12 | RO | 0x0 | バーストの AXI ID。 |
| 0x04C | ERR_ADDR | ADDR | 31:0 | RO | 0x0 | エラーになったバーストのアドレス。 |
| 0x050 | STAT_RD | COUNT | 31:0 | RO | 0x0 | 送った READ コマンドの数。 |
| 0x054 | STAT_WR | COUNT | 31:0 | RO | 0x0 | 送った WRITE コマンドの数。 |
| 0x058 | STAT_ACT | COUNT | 31:0 | RO | 0x0 | 送った ACTIVATE コマンドの数。 |
| 0x05C | STAT_REF | COUNT | 31:0 | RO | 0x0 | 送った REFRESH コマンドの数。ソフトウェアのものも含む。 |
| 0x060 | STAT_CYCLES | COUNT | 31:0 | RO | 0x0 | STATUS.BUSY が 1 だったサイクル数。 |
| 0x064 | STAT_CLEAR | CLEAR | 0 | WO | - | 1 を書くと、5 つの統計レジスタが 0 になる。 |

## 書き込みの制限

制限に合わない書き込みは PSLVERR で終わり、何も変えません。

| フィールド | 書ける値 | 書ける時 |
| --- | --- | --- |
| CTRL.ENABLE | すべての値 | 0 から 1 への変化は、CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| PINS.RESET_N | すべての値 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| PINS.CKE | すべての値 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| SW_CMD.A | すべての値 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| SW_CMD.BA | すべての値 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| SW_CMD.BG | すべての値 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| SW_CMD.OP | すべての値 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| SW_CMD.WAIT | すべての値 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| SCHED.MAX_PASS | すべての値 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| MAP.MODE | 0 から 2 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| MAP.ROWS | 0 から 2 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| REFRESH.TREFI | 64 から 8191 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| REFRESH.POSTPONE | すべての値 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM0.TRCD | 4 から 31 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM0.TRP | 4 から 31 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM0.TRAS | 16 から 63 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM0.TRTP | 4 から 15 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM1.TRC | 20 から 127 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM1.TWR | 8 から 31 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM1.TRFC | 64 から 1023 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM2.TRRD_S | 4 から 15 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM2.TRRD_L | 4 から 15 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM2.TFAW | 16 から 63 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM2.TCCD_L | 4 から 15 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM3.TWTR_S | 1 から 15 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM3.TWTR_L | 1 から 15 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| TIM3.TRTW | 4 から 31 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| LAT.CL | 9 から 24 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
| LAT.CWL | 9 から 20 | CTRL.ENABLE と STATUS.BUSY がどちらも 0 の間 |
