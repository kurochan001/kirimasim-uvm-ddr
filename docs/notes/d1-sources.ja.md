# D1：仕様書の数値の出所

[English](d1-sources.md) · 英語版が正本です。日英が食い違うときは英語版に従います。

2026-12-27 · この日、保守者が、[仕様書](../dut/ddr_mc_spec.ja.docx)を承認する前に、これらの数値を 2 つの文書と見比べました。違いはありませんでした。

## 2 つの文書

| | 文書 | リンク |
| --- | --- | --- |
| [1] | Samsung K4A8G165WC、8Gb C-die DDR4 SDRAM x16、Rev. 1.5、2017 年 4 月 | [メーカーの PDF](https://download.semiconductor.samsung.com/resources/user-manual/x16%20only_8G_C_DDR4_Samsung_Spec_Rev1.5_Apr.17.pdf) |
| [2] | Samsung DDR4 SDRAM Device Operations、Rev. 1.1、2014 年 10 月 | [メーカーの PDF](https://download.semiconductor.samsung.com/resources/device-operation-timing-diagram/DDR4_Device_Operations_Rev11_Oct_14-0.pdf) |

AI アシスタントが、ページについての質問に答えるツールを使って読みました。このツールは、表の行を取り違えることがあります。2026-12-27 には、CL 17 に別のレイテンシの符号を 1 度返しました。その後、2 か所にある同じ表を 1 行ずつ読み、仕様書の値が正しいことを確かめました。変更の後は、抜き取りではなく、すべての数値を見比べてください。

## 見る場所

| 仕様書の部分 | 場所 |
| --- | --- |
| 2.4 節のコマンドの符号 | [2] の Table 24 |
| 5.3 節の起動の手順と順番 | [2] の 1.3.1 節 |
| 5.3 節の TXPR、TMRD、TMOD、TZQINIT、TDLLK | [1] の Table 53 |
| 5.3 節の MR0 から MR6 | [2] の 1.5 節。MR0 は Table 2 と 3、書き込みレイテンシは Table 7、TCCD_L は Table 14 |
| 5.3 節の CL、CWL、TRCD、TRP、TRAS、TRC | [1] のスピードビンの表。11-11-11 は Table 31、17-17-17 は Table 34 |
| 5.3 節の TRTP、TWR、TRRD、TFAW、TCCD_L、TWTR | [1] の Table 53。この DRAM の行は 16 ビットの列が 1024 個で 2 KB なので、表では 2 KB 用の値を見る |
| 5.3 節の TRFC と TREFI | TRFC は [1] の Table 53 の終わり近くにある、8 Gbit の tRFC1。TREFI は Table 52 の 85 °C まで |
| 5.7 節の READ から WRITE、WRITE から READ | [2] の Table 61 |
| 5.8 節の、延期は 8 回まで、間隔は 9 区間まで、バンクは閉じておく | [2] の 2.26 節 |

## クロック数の計算

[1] の 14.5 節の規則を使います。制限を DRAM クロックで割り、0.025 を引いて、切り上げます。DRAM クロックは、DDR4-1600 では 1.25 ns、DDR4-2400 では 0.833 ns です。最小のクロック数もある制限では、大きい方を使います。

| フィールド | DDR4-1600 の制限 | クロック数 | DDR4-2400 の制限 | クロック数 |
| --- | --- | --- | --- | --- |
| TRCD、TRP | 13.75 ns | 11 | 14.16 ns | 17 |
| TRAS | 35 ns | 28 | 32 ns | 39 |
| TRC | 48.75 ns | 39 | 46.16 ns | 56 |
| TRTP | 7.5 ns、4 クロック | 6 | 7.5 ns、4 クロック | 9 |
| TWR | 15 ns | 12 | 15 ns | 18 |
| TRFC | 350 ns | 280 | 350 ns | 421 |
| TRRD_S | 6 ns、4 クロック | 5 | 5.3 ns、4 クロック | 7 |
| TRRD_L | 7.5 ns、4 クロック | 6 | 6.4 ns、4 クロック | 8 |
| TFAW | 35 ns、28 クロック | 28 | 30 ns、28 クロック | 36 |
| TCCD_L | 6.25 ns、5 クロック | 5 | 5 ns、5 クロック | 6 |
| TWTR_S | 2.5 ns、2 クロック | 2 | 2.5 ns、2 クロック | 3 |
| TWTR_L | 7.5 ns、4 クロック | 6 | 7.5 ns、4 クロック | 9 |
| TXPR | TRFC + 10 ns、5 クロック | 288 | TRFC + 10 ns、5 クロック | 433 |
| TMOD | 15 ns、24 クロック | 24 | 15 ns、24 クロック | 24 |

TREFI は 7.8 µs です。`clk` のサイクル数に切り下げて、1560 と 2340 になります。TRTW は CL - CWL + 6 です。6 の内訳は、バーストの半分の 4、1 クロック、プリアンブルの 1 クロックです。

リセットの後の `TIM0` から `TIM3`、`LAT`、`REFRESH` は、DDR4-1600 の値です（[レジスタ](../dut/registers.ja.md)）。
