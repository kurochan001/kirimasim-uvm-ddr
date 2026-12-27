# D1：仕様書の数値の出所

[English](d1-sources.md) · 英語版が正本です。日英が食い違うときは英語版に従います。

2026-12-27 · [仕様書](../dut/ddr_mc_spec.ja.docx)を承認する前に数値を見比べる、保守者向け。

## 2 つの文書

| | 文書 | リンク |
| --- | --- | --- |
| [1] | Samsung K4A8G165WC、8Gb C-die DDR4 SDRAM x16、Rev. 1.5、2017 年 4 月 | [メーカーの PDF](https://download.semiconductor.samsung.com/resources/user-manual/x16%20only_8G_C_DDR4_Samsung_Spec_Rev1.5_Apr.17.pdf) |
| [2] | Samsung DDR4 SDRAM Device Operations、Rev. 1.1、2014 年 10 月 | [メーカーの PDF](https://download.semiconductor.samsung.com/resources/device-operation-timing-diagram/DDR4_Device_Operations_Rev11_Oct_14-0.pdf) |

AI アシスタントが、ページについての質問に答えるツールを使って読みました。人は、まだ数値を見比べていません。このツールは、表の行を取り違えることがあります。2026-12-27 には、CL 17 に別のレイテンシの符号を 1 度返しました。その後、2 か所にある同じ表を 1 行ずつ読み、仕様書の値が正しいことを確かめました。抜き取りではなく、すべての数値を見比べてください。

## 見る場所

| 仕様書の部分 | 場所 |
| --- | --- |
| 2.4 節のコマンドの符号 | [2] の Table 24、特に注 4。V は値を使わない場合も 0 か 1 に確定させます。X は不定でも構いません。長短の校正を A10 で選び、ZQCL では 1 にします |
| 2.4 節のデータとマスクの端子 | [1] の 3.1 節と 4 節。PHY は 1 で有効なマスクの各ビットを反転して DML_n と DMU_n に出します。対応する DQSL または DQSU の両エッジで、端子が 0 ならそのバイトをマスクします |
| 5.3 節の起動手順とコマンド順 | [2] の 1.3.1 節と Figure 1、[1] の Table 53（tCKSRX）。CKE を上げる前に CK を max(10 ns, 5 tCK) 以上安定させます。CKE を上げるエッジと空きスロットでは DES を使います。MR0 からの tDLLK と ZQCL からの tZQinit の両方が過ぎるまで、CKE は 1、ODT は一定に保ちます |
| 5.3 節の TXPR、TMRD、TMOD、TZQINIT、TDLLK | [1] の Table 53 |
| 5.3 節の MR0 から MR6 | [2] の 1.5 節。MR0 は Table 2 と 3、書き込みレイテンシは Table 7、TCCD_L は Table 14 |
| 5.3 節の CL、CWL、TRCD、TRP、TRAS、TRC | [1] のスピードビンの表。11-11-11 は Table 31、17-17-17 は Table 34 |
| 5.3 節の TRTP、TWR、TRRD、TFAW、TCCD_L、TWTR | [1] の Table 53。この DRAM の行は 16 ビットの列が 1024 個で 2 KB なので、表では 2 KB 用の値を見る |
| 5.3 節の TRFC と TREFI | [1] の Table 53（8 Gbit の tRFC1）と Table 5、52。両設定ともケース温度が 0 °C 以上 85 °C 以下の場合です。85 °C を超えて 95 °C 以下では平均間隔が 3.9 µs に短くなります |
| 5.7 節と 5.8 節の ACTIVATE | [1] の Table 31 と 34。ACTIVATE から同じバンクの次の ACTIVATE までと、REFRESH までの両方に tRC が適用されます。tRAS の上限である 9 × tREFI 以内にそのバンクを PRECHARGE します |
| 5.7 節の READ から WRITE、WRITE から READ | [2] の Figure 78 と Table 61、tWTR は [1] の Table 53。Table 61 の見出しには DDR4-2400 がありません。本プロジェクトではこの速度にも BL8 の同じ式を適用します |
| 5.8 節の 1 倍速リフレッシュ | [2] の 2.26 節と Figure 137、138。全バンクを閉じて tRP を待ちます。延期は 8 回まで、間隔は 9 × tREFI 以下、任意の 2 × tREFI 内で 16 回までです。コントローラはバンクを閉じる時間を見込み、POSTPONE の上限を 7 にします |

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
| TXPR | 350 ns + 10 ns、5 クロック | 288 | 350 ns + 10 ns、5 クロック | 433 |
| TMOD | 15 ns、24 クロック | 24 | 15 ns、24 クロック | 24 |

BL8 で書き込みプリアンブルが 1 クロックなら、TRTW は CL − CWL + 4 + 1 + 1 で、8 と 11 DRAM クロックになります。逆方向は CWL + 4 に、同一グループなら TWTR_L、別グループなら TWTR_S を加えます。順に DDR4-1600 で 19 と 15、DDR4-2400 で 25 と 19 DRAM クロックです。

平均間隔 tREFI の 7.8 µs を `floor(7800 ns / (4 × tCK))` で換算すると、`clk` の 1560 と 2340 サイクルになります。ソフトウェアとハードウェアで制御を切り替えるときも、端子でのリフレッシュの計数は続けます。テストでタイマを短縮するとコントローラが未処理のリフレッシュを数える間隔が変わります。デバイス側の制限には引き続きデバイスの tREFI を使います。

## DRAM クロックからソフトウェアの待ち時間への換算

仕様書 5.2 節の `SW_CMD.WAIT` の単位は `clk` のサイクルです。ソフトウェアがフェーズ 0 に出す 2 コマンドの間隔は、最低 `4 × (WAIT + 1)` DRAM クロックです。必要な間隔が N DRAM クロックなら `WAIT + 1 ≥ ceil(N / 4)` で足ります。WAIT に `ceil(N / 4)` を設定すれば 1 サイクルの余裕があり、TMRD は 2、TMOD は 6、TZQINIT は 256 です。RESET_n と CKE の待ち時間は PINS 書き込み後の遅れを見込み、端子の変化を起点としてサイクル単位に切り上げます。

リセットの後の `TIM0` から `TIM3`、`LAT`、`REFRESH` は、DDR4-1600 の値です（[レジスタ](../dut/registers.ja.md)）。
