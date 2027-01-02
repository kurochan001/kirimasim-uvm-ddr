# kirimasim-uvm-ddr の引き継ぎ

[English](HANDOFF.md) · 英語版が正本です。日英が食い違うときは英語版に従います。

2027-01-02 · Claude Code と Codex 向け

次の人やアシスタントが知るべきことを書きます。短く保ち、作業が進んだら直します。

2026-12-30 に [native の固定版を更新](docs/notes/native-597689a.ja.md)しました。全 11 対象を両検査器に渡します。全体の約束を調べる実験はサインオフの対象外です。

## 現在地

| 段階 | 内容 | 状態 | 記録 |
| --- | --- | --- | --- |
| D0 | リポジトリと試行 | 完了 | [試行](docs/notes/d0-trials.ja.md) |
| D1 | 仕様書、レジスタ、検証項目表、計画のワークブック | 完了、承認済み | [出所](docs/notes/d1-sources.ja.md)、[質問票](docs/notes/questions.ja.md) |
| D2 | RTL と、そのシミュレーションとフォーマルの対象 | 完了 | [記録](docs/notes/d2-rtl.ja.md)、[レビュー](docs/notes/review-d2.ja.md) |
| D3 | エージェント `axi4_mgr` | 完了 | [記録](docs/notes/d3-axi4-mgr.ja.md)、[レビュー](docs/notes/review-d3.ja.md) |
| D4 | DRAM と PHY のモデル、チェッカー `ddr_rules` | 完了 | [モデル](docs/notes/d4-model.ja.md)、[チェッカー](docs/notes/d4-rules.ja.md)、[レビュー](docs/notes/review-d4.ja.md) |
| D5 | UVM の検証環境、C のドライバー、優先度 1 の 33 項目と優先度 2 の 4 項目のテスト 48 本 | 完了 | [記録](docs/notes/d5-bench.ja.md)、[レビュー](docs/notes/review-d5.ja.md) |
| D6 | カバレッジとランダムな通信 | 2026-12-29 から作業中 | [引き継ぎ](docs/notes/d6-handoff.ja.md)、[記録](docs/notes/d6.ja.md)、[レビュー](docs/notes/review-d6-rtl.ja.md) |
| D7 から D10 | 差し込み口、チップトップ、LiteDRAM、サインオフ | 未着手。段階ごとに了承が要る | [計画の段階](docs/ddr/PLAN.ja.md#段階) |

2026-12-27、保守者が[計画の 8 つの質問](docs/ddr/PLAN.ja.md#質問と答え)のすべてにおすすめの答えを選び、段階 D0 と D1 の開始を了承しました。同じ日の後で、D2、D3、D4 の開始も了承しました。2026-12-28 に、保守者は D5 の開始を、D2 から D4 の完了の承認より前に了承しました。2026-12-29 に、D2、D3、D4 を、同じ日の後で D5 も完了と判断し、kirimasim 0.7.5 への移行の開始を、午後には D6 の開始を了承しました。D7 から D10 は、段階ごとに了承が要ります。2026-12-28 に、保守者が D2 のレビューの 19 と 20 におすすめの答えを選びました。また、D2 のセッションが自分で作業を続ける間について、そのセッションがすすめる選択を前もって了承しました。

D2 は終わりました。Codex が[レビュー](docs/notes/review-d2.ja.md)し、見つかった点を D2 のセッションが直しました。設計の誤りが 1 つ（読み出しのバーストが、いつまでも待たされることがあった）と、弱い検査が 17 件です。2026-12-28 の その後の確認では、設計に新しい不具合はなく、検査についてさらに 18 件が見つかり、これも直しました。同じ日に、D5 の検証環境が[設計の 2 つ目の不具合](docs/notes/d2-rtl.ja.md#d5-のベンチが見つけた不具合)を見つけました。無効にしてすぐ有効に戻すと、`TFAW` が守られないことがありました。これも直しました。どの修正も Codex が確認し、未対応の指摘はありません。ブロック、選んだこと、結果、修正、未確認のことは、[記録](docs/notes/d2-rtl.ja.md)にあります。まとめると次のとおりです。

- [rtl/](rtl/) に、レジスタのほか 12 ファイルの RTL。
- フォーマルの対象 11 個。すべて合格します。
- 埋め込んだバグ 38 個。どれもシミュレーションで見つかり、うち 20 個ではプロパティも破れます。
- 小さなブロックと設計全体の、ランダムな入力のシミュレーション `mc_*` と `ddr_mc_*`。UVM の検証環境ではありません。
- 7.2 節の最初の測定。どの上限も守れています。

D3 は終わりました。AXI4 のポートでマスタの役をするエージェント [axi4_mgr](tb/agents/axi4_mgr/axi4_mgr_agent_pkg.sv) です。選んだことと結果は[記録](docs/notes/d3-axi4-mgr.ja.md)にあります。自己テストは合格し、埋めた故障 24 個はすべて見つかりました。Codex が 5 回[確認](docs/notes/review-d3.ja.md)し、検証環境について 13 件、埋め込んだバグを試すスクリプトについて 4 件を指摘しました。どれも直しました。最後の確認では、新しい指摘はありませんでした。

D4 は終わりました。RTL を見ていない 2 つのセッションが書きました。DRAM と PHY のモデル（[記録](docs/notes/d4-model.ja.md)）と、モニターとチェッカー `ddr_rules`（[記録](docs/notes/d4-rules.ja.md)）で、どれも [tb/ddr/](tb/ddr/) にあります。Codex が[レビュー](docs/notes/review-d4.ja.md)しました。2 つのセッションが、それぞれ自分の分の指摘だけを受け取って直しました。2026-12-28 に、Codex はモデルを 7 回、モニターとチェッカーを 6 回見ました。見つかった点はすべて直し、未対応の指摘はありません。Q-32 から Q-38 と Q-40 の答えは、それぞれのファイルに入っています。D2 のセッションは、これらのファイルも、このレビューも読んでいません。

D5 は終わりました。`tb/env/` に検証環境、`tb/sw/` に C のドライバ、`tb/tests/` にテスト、`tb/top/` に最上位があります。書いたセッションは、RTL、モデル、チェッカーのすべてを見てかまいません。[tb/sim.toml](tb/sim.toml) には、D5 の終わりに 48 個のテストがありました。`python3 scripts/dv.py sim --test t_random --seed 1` で 1 つを動かせます。テストは優先度 1 の項目を対象にし、項目表にその名前があります。埋め込んだバグ `scb_*`、`top_cke_*`、`driver_cwl_high` は、検証環境を試します。Codex の[レビュー](docs/notes/review-d5.ja.md)では指摘が 15 件あり、RTL の不具合はありませんでした。すべて修正済みで、未対応の指摘はありません。最後の修正は、レビューを書いていない Codex のセッションが行いました。機能回帰は `de4df7e` で 107 回のシミュレーションがすべて合格し、macOS では全検査も合格しました（[記録](docs/notes/d5-bench.ja.md)）。[`bc769e4` の CI](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52359724992) は、Ubuntu も含めてすべて合格しました。Ubuntu では、埋め込んだバグの検査に 62 分、後の実行では 37 分かかりました。制限は検査が 80 分、ジョブが 90 分なので、D6 の開始からは 2 つ、2027-01-02 からは 3 つのジョブで分担しています。

D6 は作業中です。2027-01-02 に、112 項目のすべてに、テスト、フォーマルの対象、合格したレビューのどれかがそろいました。計画の 12 個のバグも、すべて `main` にあります。カバレッジで残った点は[仕分け](docs/notes/d6-unreached.ja.md)を終えました。残りは、3 回続けての夜間の回帰と、別のセッションによるレビューです。結果は[記録](docs/notes/d6.ja.md)に、次の作業と保守者の判断を待つものは[引き継ぎ](docs/notes/d6-handoff.ja.md)にあります。

D0 は終わりました。

- このリポジトリ。テンプレートの `4f01bf7` から `dv.py create` で作り、[project.toml](project.toml) の決まりをすべて有効にしました。
- [計画](docs/ddr/PLAN.ja.md)の第 2 版。テンプレートからここへ移しました。
- 3 つの[試行](docs/notes/d0-trials.ja.md)：端子、ページに分けた DRAM の内容、2 つのクロックのアサーション。検査 `sims` が、短くした形の `d0_pins`、`d0_pages`、`d0_two_clocks`、`d0_gaps` を動かします。

このリポジトリは、2026-12-29 から公開しています。`main` への強制 push は GitHub の設定で拒否します。セキュリティの問題は、非公開で報告できます。

検査は、最初の [CI](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52024700983) で ubuntu-24.04 と macos-26 の両方に合格しました。使ったのは UVM 2020.3.2 と kirimasim 0.7.1 です。2026-12-27 に、計画の質問 6 のとおり、テンプレートに続いて kirimasim 0.7.4 に移しました（[確認結果](docs/notes/kirimasim-0.7.4.ja.md)）。0.7.4 でも、両方の環境で検査に[合格しました](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52041857281)。2026-12-29 には [0.7.5](docs/notes/kirimasim-0.7.5.ja.md) に移し、両方の環境で検査に[合格しました](https://github.com/kurochan001/kirimasim-uvm-ddr/actions/runs/52455712774)。2027-01-02 には [0.7.6](docs/notes/kirimasim-0.7.6.ja.md) に移し、macOS では、回帰のどの実行も 0.7.5 と同じ結果になりました。スクリプトと共通の部品は、それ以外は `4f01bf7` のままです。テンプレートのその後の変更は取り込んでいません。

D1 は終わりました。2026-12-27 に、保守者が、5.3 節の数値をその節が挙げる 2 つの文書と比べ、仕様書、検証項目表、計画のワークブックを読んで、`b02cb0d` の時点の 3 つを承認しました。2026-12-29 に、その後の変更もすべて承認しました（[質問票](docs/notes/questions.ja.md#読んで承認が要るもの)の A-01 から A-03）。仕様書の 37 か所、要求 23 件、検証項目 59 件、注記 4 件、計画のワークブックの 29 行です。5.3 節の表の数値とリセット値は、この中にありません。この時点で `draft` の行はありませんでした。変えた行は、承認を受け直します。D6 で変えた項目表の行は `draft` に戻っていて、承認を待っています。D1 の成果物は次のとおりです。

- 仕様書の第 1.0 版。Word の[英語版](docs/dut/ddr_mc_spec.docx)と[日本語版](docs/dut/ddr_mc_spec.ja.docx)、`vplan/` にあるそのテキスト。
- 仕様書の数値の[出所](docs/notes/d1-sources.ja.md)。
- [レジスタの記述](rtl/regs/ddr_mc_regs.toml)。レジスタは 23 個で、`scripts/gen_regs.py` がここから 4 種類のファイルを作ります。シミュレーション `regs_limits` が、各フィールドに限度ちょうどの値と、その隣の値を書きます。
- 検証項目表 [vplan/ddr_mc_items.xlsx](vplan/ddr_mc_items.xlsx)。要求 172 件、項目 112 件で、うち優先度 1 は 33 件です。仕様書のどの文も、引用か注記があります。未回答の質問はありません。
- 計画のワークブック [vplan/ddr_mc_plan.xlsx](vplan/ddr_mc_plan.xlsx)。戦略 21 行、基準 15 件、リスク 12 件、12 週間の作業 37 件です。

`dv.py vplan check` のエラーと警告は 0 件です。[設定値のテスト](tests/test_ddr_spec.py)で 5.3 節の待ち時間、設定値、モードレジスタの値を再計算し、リセット値と照合します。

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
| 性能 | 限度は 6 つ。見積もりから始めたもので、D2 の RTL は[すべて守る](docs/notes/d2-rtl.ja.md#性能) | 7.2、10.1 |

## 次の作業

1. 検証環境で、モデルかチェッカーに誤りが見つかったら、その部分の担当のセッションが直します。D4 の 2 つのセッションは分けたままにします（[決まり](AGENTS.ja.md#だれが何を見てよいか)）。どちらも、`rtl/`、`tests/sims/mc/`、D2 の記録、レビューの依頼、レビューの記録、`docs/diagrams/` の図 `mc_*` とそのレビュー `review-diagrams`、`review-schematics`、互いのファイルを読みません。D0 と D1 のセッションは、D4 のどちらの部分も行いません。
2. D6 は[引き継ぎ](docs/notes/d6-handoff.ja.md)のとおりに続けます。残りは、夜間の回帰、各部分のレビュー、[どの実行も届かない点](docs/notes/d6-unreached.ja.md)についての保守者の判断です。段階をまとめるのは D2 のセッションで、モデルとチェッカーは引き続き読みません。kirimasim-unr は、アサーションが失敗するブロックを除いて、[0.7.5 で使えます](docs/notes/kirimasim-0.7.5.ja.md#075-での-kirimasim-unr)。

## Word と Excel のファイルを変えた後

ワークブックへの書き込みは、Excel で閉じている間だけにします。Word と Excel は、保存したファイルに人の名前を入れます。検査 `content` は、そのようなファイルを拒みます。

| 変えたもの | 実行するもの（この順） |
| --- | --- |
| 仕様書 | `python3 scripts/dv.py vplan extract docs/dut/ddr_mc_spec.docx`、`python3 scripts/dv.py vplan registers`、続けて検証項目表の行のコマンド |
| レジスタの記述 | `python3 scripts/gen_regs.py rtl/regs/ddr_mc_regs.toml`、両方の Word のファイルのレジスタの表を手で修正、続けて仕様書の行のコマンド |
| 検証項目表 | `python3 scripts/dv.py vplan sources`、`python3 scripts/dv.py vplan check`、`python3 scripts/dv.py vplan export` |
| 計画のワークブック | `python3 scripts/dv.py vplan check`、`python3 scripts/dv.py vplan export` |

## ツールの場所

- kirimasim は 0.7.6 に固定しています。Linux x86-64 と macOS arm64 のリリースのアーカイブを使います。実行ファイルは、変数 `KIRIMASIM` で指定します。
- kirimasim-regress は、[tools.lock.json](tools.lock.json) のコミットで、`KIRIMA_TOOLS` が示すディレクトリに置きます。`vplan check` と `vplan export` に必要です。
- UVM 2020.3.2 は `python3 scripts/dv.py fetch-uvm` で取得します。UVM を使う試行は、CI の Linux と macOS、手元の Mac で合格しています。
- フォーマルのチェッカー 2 つと kirimasim-unr は、[tools.lock.json](tools.lock.json) のコミットで、`KIRIMA_TOOLS` が示すディレクトリに置きます。ビルドの方法は[ガイド](docs/guide/formal-tools.ja.md)にあります。検査 `formal` と `unr` に必要です。
- kirimasim-vscode は、[tools.lock.json](tools.lock.json) のコミットで、同じディレクトリに置きます。Node.js も要ります。どちらも、RTL を変えた後に `scripts/schematic.py` で[回路図](docs/notes/d2-rtl.ja.md#回路図)を描き直すときだけ使います。コマンドはその節にあります。回路図の検査には要りません。

## 保守者への質問

[1 つの文書](docs/notes/questions.ja.md)にまとめ、それぞれにおすすめの答えを付けました。Q-01 から Q-41 は回答済みです。最後の節の A-01 から A-04 も、すべて済みました。

## 未確認

案件について未確認のことは、[計画](docs/ddr/PLAN.ja.md#未確認のこと)と [D0 の記録](docs/notes/d0-trials.ja.md#未確認)にあります。そのほかは次のとおりです。

| 内容 | 確かめ方 |
| --- | --- |
| Word と Excel での表示。LibreOffice では正しく表示される | 一度開く |
| 計画のワークブックで、保守者の時間を週に半日としたことと、ほかの工数の見積もり | 保守者がシート `team` を直す |
