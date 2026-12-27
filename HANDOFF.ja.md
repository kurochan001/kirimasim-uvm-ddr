# kirimasim-uvm-ddr の引き継ぎ

[English](HANDOFF.md) · 英語版が正本です。日英が食い違うときは英語版に従います。

2026-12-27 · Claude Code と Codex 向け

次の人やアシスタントが知るべきことを書きます。短く保ち、作業が進んだら直します。

## 現在地

2026-12-27、保守者が[計画の 8 つの質問](docs/ddr/PLAN.ja.md#質問と答え)のすべてにおすすめの答えを選び、段階 D0 と D1 の開始を了承しました。同じ日の後で、D2、D3、D4 の開始も了承しました。D5 から D10 は、段階ごとに了承が要ります。

D0 は終わりました。

- このリポジトリ。テンプレートの `4f01bf7` から `dv.py create` で作り、[project.toml](project.toml) の決まりをすべて有効にしました。
- [計画](docs/ddr/PLAN.ja.md)の第 2 版。テンプレートからここへ移しました。
- 3 つの[試行](docs/notes/d0-trials.ja.md)：端子、ページに分けた DRAM の内容、2 つのクロックのアサーション。検査 `sims` が、短くした形の `d0_pins`、`d0_pages`、`d0_two_clocks`、`d0_gaps` を動かします。

検査は、最初の [CI](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52024700983) で ubuntu-24.04 と macos-26 の両方に合格しました。使ったのは UVM 2020.3.2 と kirimasim 0.7.1 です。2026-12-27 に、計画の質問 6 のとおり、テンプレートに続いて kirimasim 0.7.4 に移しました（[確認結果](docs/notes/kirimasim-0.7.4.ja.md)）。0.7.4 でも、両方の環境で検査に[合格しました](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52041857281)。スクリプトと共通の部品は、それ以外は `4f01bf7` のままです。テンプレートのその後の変更は取り込んでいません。

D1 は書き終わりました。2026-12-27 に、保守者が、5.3 節の数値をその節が挙げる 2 つの文書と比べ、仕様書、検証項目表、計画のワークブックを読んで、`b02cb0d` の時点の 3 つを承認しました。同じ日の後で、`9a5051e` が仕様書の 24 か所、要求 18 件、項目 35 件、注記 1 件、計画のワークブックの 5 行と対象範囲を変えました。これらの状態は `draft` で、承認を受け直します。5.3 節の表の数値とリセット値は、1 つも変わっていません。D1 の成果物は次のとおりです。

- 仕様書の第 1.0 版。Word の[英語版](docs/dut/ddr_mc_spec.docx)と[日本語版](docs/dut/ddr_mc_spec.ja.docx)、`vplan/` にあるそのテキスト。
- 仕様書の数値の[出所](docs/notes/d1-sources.ja.md)。
- [レジスタの記述](rtl/regs/ddr_mc_regs.toml)。レジスタは 23 個で、`scripts/gen_regs.py` がここから 4 種類のファイルを作ります。シミュレーション `regs_limits` が、各フィールドに限度ちょうどの値と、その隣の値を書きます。
- 検証項目表 [vplan/ddr_mc_items.xlsx](vplan/ddr_mc_items.xlsx)。要求 167 件、項目 112 件で、うち優先度 1 は 33 件です。仕様書のどの文も、引用か注記があります。未回答の質問はありません。
- 計画のワークブック [vplan/ddr_mc_plan.xlsx](vplan/ddr_mc_plan.xlsx)。戦略 18 行、基準 15 件、リスク 12 件、12 週間の作業 37 件です。

`dv.py vplan check` のエラーと警告は 0 件です。[設定値のテスト](tests/test_ddr_spec.py)で 5.3 節の待ち時間、設定値、モードレジスタの値を再計算し、リセット値と照合します。承認を待つ行では、端子の負論理マスク、TRC の 2 つの適用先、停止と再開をまたぐリフレッシュの制限、検証計画で分けた試験専用の設定を先に確認してください。

### 仕様書で決めたこと

次の点は、計画では決まっていませんでした。

| 点 | 決めたこと | 節 |
| --- | --- | --- |
| デバイス | データ 16 ビット、8 Gbit の DDR4 SDRAM 1 個。4 バンクのバンクグループが 2 つ、1 GiB | 5.3、5.4 |
| バースト | 1 ビート 8 バイトの INCR で、1 から 256 ビート。それ以外は SLVERR、メモリの外は DECERR | 2.3、6.2 |
| 書き込み | データが DRAM に入る前に応答を返す。その後の読み出しには、書いたデータが見える | 2.3、5.5 |
| 順番 | 16 バイトの同じラインへの要求は、順番を守る。それ以外は、レジスタで決めた回数まで追い越せる。計画では待ち時間の上限だったが、端子からは見えないので変えた | 5.5、5.6 |
| リフレッシュ | 7 回分まで延期できる。2 つの REFRESH の間隔が 9 区間より短くなるようにした | 5.8 |
| 起動 | ソフトウェアが、1 つのレジスタでコマンドを送る。コマンドの後の待ちも、同じレジスタで指定する | 5.2、5.3 |
| 入れないもの | 自動プリチャージ、バーストチョップ、セルフリフレッシュ、パワーダウン、短い校正、終端、パリティ、CRC、データバス反転 | 2.4、5.3 |
| 性能 | 限度は 6 つ。D2 で測るまでは、すべて見積もり | 7.2、10.1 |

## 次の作業

1. D2、D3、D4 を行います。互いを待ちません。D2 は、D1 の承認を記録した Claude Code のセッションが行います。D4 の DRAM のモデルと `ddr_rules` には、それぞれ別のセッションが要ります（[決まり](AGENTS.ja.md#だれが何を見てよいか)）。D0 と D1 を書いたセッションが行えるのは、D3 だけです。
2. kirimasim 0.7.4 の次のリリースが出たら、`d0_gaps` を動かします。不足 1 がなくなっているはずです。

## Word と Excel のファイルを変えた後

ワークブックへの書き込みは、Excel で閉じている間だけにします。Word と Excel は、保存したファイルに人の名前を入れます。検査 `content` は、そのようなファイルを拒みます。

| 変えたもの | 実行するもの（この順） |
| --- | --- |
| 仕様書 | `python3 scripts/dv.py vplan extract docs/dut/ddr_mc_spec.docx`、`python3 scripts/dv.py vplan registers`、続けて検証項目表の行のコマンド |
| レジスタの記述 | `python3 scripts/gen_regs.py rtl/regs/ddr_mc_regs.toml`、両方の Word のファイルのレジスタの表を手で修正、続けて仕様書の行のコマンド |
| 検証項目表 | `python3 scripts/dv.py vplan sources`、`python3 scripts/dv.py vplan check`、`python3 scripts/dv.py vplan export` |
| 計画のワークブック | `python3 scripts/dv.py vplan check`、`python3 scripts/dv.py vplan export` |

## ツールの場所

- kirimasim は、テンプレートと同じ 0.7.4 に固定しています。Linux x86-64 と macOS arm64 のリリースのアーカイブを使います。実行ファイルは、変数 `KIRIMASIM` で指定します。
- kirimasim-regress は、[tools.lock.json](tools.lock.json) のコミットで、`KIRIMA_TOOLS` が示すディレクトリに置きます。`vplan check` と `vplan export` に必要です。
- UVM 2020.3.2 は `python3 scripts/dv.py fetch-uvm` で取得します。UVM を使う試行は、CI の Linux と macOS、手元の Mac で合格しています。
- フォーマルのチェッカーと kirimasim-unr は、D2 から必要です。ここではまだビルドしていません。

## 保守者への質問

- `9a5051e` が仕様書、検証項目表、計画のワークブックで変えた部分の承認。
- D0 で見つけた [kirimasim の 3 つの不足](docs/notes/d0-trials.ja.md#不足)のうち、1 と 3 の Issue は kirimasim にすでにあります。不足 2 は未提出です。おすすめは、規格の条項を読んでから出すことです。

## 未確認

案件について未確認のことは、[計画](docs/ddr/PLAN.ja.md#未確認のこと)と [D0 の記録](docs/notes/d0-trials.ja.md#未確認)にあります。そのほかは次のとおりです。

| 内容 | 確かめ方 |
| --- | --- |
| Word と Excel での表示。LibreOffice では正しく表示される | 一度開く |
| 計画のワークブックで、保守者の時間を週に半日としたことと、ほかの工数の見積もり | 保守者がシート `team` を直す |
