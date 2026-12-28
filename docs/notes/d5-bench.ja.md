# 段階 D5 の記録：ddr_mc のベンチ

[English](d5-bench.md) · 英語版が正です。違いがあるときは英語版に従います。

確認した環境：kirimasim 0.7.4、UVM 2020.3.2。

[計画](../ddr/PLAN.ja.md#段階)の段階 D5 が求める、ブロック全体の UVM ベンチです。エージェント、C ドライバ、スコアボード、[D4](d4-model.ja.md) のモデル、検査 [ddr_rules](d4-rules.ja.md) からなります。RTL を読んでいないセッションが、仕様書から書きました。まだ誰もレビューしていません。

## 仕組み

| 部品 | 役割 |
| --- | --- |
| [ddr_mc_driver.c](../../sw/ddr_mc_driver.c) | C ドライバ。5.3 節のとおりに DRAM を立ち上げ、ブロックを有効・無効にし、ソフトウェアのリフレッシュを送る。動かす側に求める関数は、レジスタの読み出し、書き込み、待ちの 3 つ |
| [ddr_mc_sw_pkg.sv](../../tb/sw/ddr_mc_sw_pkg.sv)、[ddr_mc_dpi.c](../../tb/sw/ddr_mc_dpi.c) | ベンチの中でドライバを動かす側 |
| [ddr_mc_probe.sv](../../tb/env/ddr_mc_probe.sv) | ブロックの全ポートを、サイクルごとに 1 つの値にまとめる |
| [ddr_mc_scoreboard.svh](../../tb/env/ddr_mc_scoreboard.svh) | 毎サイクルを仕様書と比べる |
| [ddr_mc_order.svh](../../tb/env/ddr_mc_order.svh) | 5.5 節の要求の順序のうち、ポートから分かる部分 |
| [ddr_mc_refresh_time.svh](../../tb/env/ddr_mc_refresh_time.svh) | 緊急のリフレッシュと、待っている要求がないときに期限の来たリフレッシュの、40 サイクル |
| [ddr_mc_status.svh](../../tb/env/ddr_mc_status.svh) | リフレッシュの負債、INT_STATUS、エラーログ、カウンタを範囲で持つ |
| [ddr_mc_perf_monitor.svh](../../tb/env/ddr_mc_perf_monitor.svh) | 7 章が上限を決めている値を測り、7.1 節の条件を見張る |
| [ddr_mc_checks.sv](../../tb/env/ddr_mc_checks.sv) | `ddr_rules` を PHY インターフェースとピンの 2 か所につなぎ、CL と CWL をモードレジスタと比べる |
| [ddr_mc_env.svh](../../tb/env/ddr_mc_env.svh) | エージェント、レジスタモデルとその予測器、上の部品をつなぐ |
| [tb_ddr_mc.sv](../../tb/top/tb_ddr_mc.sv) | ブロック、エージェント、PHY と DRAM のモデル |
| [tb/tests/](../../tb/tests/ddr_mc_test_pkg.sv) | テスト。一覧は [sim.toml](../../tb/sim.toml) |
| [tb_ddr_scoreboard.sv](../../tests/sims/bench/tb_ddr_scoreboard.sv)、[driver_host.c](../../tests/sims/bench/driver_host.c) | スコアボードとモニタの自己テストと、ホスト上でのドライバのテスト |

### スコアボードが比べるもの

スコアボードは、全ポートの記録をサイクルごとに 1 つ受け取り、4 サイクル前のサイクルを判定します。ブロックが一部のレジスタを、数える対象のコマンドより最大 3 サイクル早く変えてよいためです。そのためテストの終わりには、何もしないサイクルを少し置きます。

- データ：1 つのラインへのコマンドから、そのラインの要求の順序が分かります。READ が PHY インターフェースに出た時点で、READ が返すべき各バイトの値が決まります。各ビートの 8 バイトすべてを比べます。誰も書いていないバイトだけは比べません。
- 順序：応答済みの書き込みは、あとからアドレスが来た読み出しより前に立ちます。終わった読み出しは、あとからアドレスが来た書き込みより前に立ちます。それ以外は決まっていないので、どちらの順序も受け入れます。全ラインから分かった順序を 1 つにつなげて判定します。
- コマンド：各要求に READ か WRITE が 1 つずつ対応します。ACTIVATE と PRECHARGE には 5.6 節の理由が要ります。
- リフレッシュ：緊急のリフレッシュと、待っている要求がないときに期限の来たリフレッシュには、40 サイクル以内に REFRESH が出ます。緊急になって 3 サイクル目からは、ACTIVATE、READ、WRITE は出ません。REFRESH のための PRECHARGE のあとは、その REFRESH がブロックの次のコマンドです。無効化をはさんでも同じです（Q-38）。
- 範囲：STATUS.BUSY、負債、INT_STATUS、カウンタのように、仕様書が数サイクルの幅を許しているものは、必ず成り立つことと、成り立ってよいことの両方を持ちます。レジスタの読み出しと irq で範囲を狭めます。Q-27 と Q-28 の回答を受けて、範囲の端はサイクル単位で正確になりました。
- 期限：各バーストは 20,000 サイクル以内に終わります。ほかのバーストが進んでいても同じです。

次のものは判定しません。

| 対象 | 判定するもの |
| --- | --- |
| コマンドの間隔と、データのあるスロット | `ddr_rules` |
| レジスタの CL、CWL とモードレジスタの一致 | `ddr_mc_checks` が、ブロックを有効にするたびに比べる |
| AXI4 と APB の規則 | 2 つのインターフェースのアサーション |
| 書き込みが本当に DRAM に届いたか | DRAM のモデル。同じラインの次の読み出しで分かる |
| 順序がポートから分からない読み出しと書き込みの間の追い越し | D2 のプロパティ `ap_max_pass`。スコアボードは順序が確かなときだけ追い越しを数えるので、この場合の上限は少し甘い |

### テスト

優先度 1 の項目には、[項目表](../../vplan/ddr_mc_items.xlsx)の中でそれぞれ専用のテストがあり、2 つ目のテストを持つ項目もあります。目標が 1 つでも起きなければ、テストはエラーで終わります。目標は、項目の「網羅すること」の列です。

| `tb/tests/` のファイル | テスト | 判定の方法 |
| --- | --- | --- |
| [ddr_mc_start_tests.svh](../../tb/tests/ddr_mc_start_tests.svh) | `t_start_1600`、`t_start_2400` | 検査とモデルが立ち上げを見張り、ラインを読み戻す |
| [ddr_mc_rule_tests.svh](../../tb/tests/ddr_mc_rule_tests.svh) | `t_reset_values`、`t_access`、`t_field_limits`、`t_refused_access`、`t_reset_state`、`t_irq`、`t_events`、`t_shapes`、`t_log`、`t_pins` | 3 章、4 章、6 章から書いた、テスト自身の表と比べる |
| [ddr_mc_register_tests.svh](../../tb/tests/ddr_mc_register_tests.svh) | `t_registers`、`t_software` | スコアボード。`t_software` は SW_CMD の各コードを 100 回以上、どのビットも両方の値で送る |
| [ddr_mc_axi_tests.svh](../../tb/tests/ddr_mc_axi_tests.svh) | `t_write_read`、`t_lengths`、`t_lengths_between`、`t_strobes`、`t_map`、`t_read_after_write`、`t_passes` | バーストとその応答だけを知る、テスト自身の小さなメモリと比べる。`t_map` は、5.4 節が示す DRAM の場所も見る |
| [ddr_mc_refresh_tests.svh](../../tb/tests/ddr_mc_refresh_tests.svh) | `t_enable`、`t_enable_long`、`t_disable`、`t_refresh_load`、`t_refresh_load_2400`、`t_refresh_urgent`、`t_refresh_idle` | `ddr_rules` とスコアボードと、テスト自身の計数 |
| [ddr_mc_limit_tests.svh](../../tb/tests/ddr_mc_limit_tests.svh) | `t_limits`、`t_bank_limits`、`t_rank_limits`、`t_refresh_limits`、`t_faw_over_enable`、`t_turn_over_enable` | `ddr_rules`。制限値ちょうどの間隔があったかも分かる |
| [ddr_mc_goal_tests.svh](../../tb/tests/ddr_mc_goal_tests.svh) | `t_apb_rules`、`t_axi_rules`、`t_codes`、`t_data_slots`、`t_requests`、`t_banks`、`t_counters` | これらの項目は、アサーション、`ddr_rules`、スコアボードがすべてのテストで判定している。このテストは `t_random` のランダムなトラフィックで、1 つの項目の場合が実際に起きたことを示す |
| [ddr_mc_traffic_tests.svh](../../tb/tests/ddr_mc_traffic_tests.svh)、[ddr_mc_refused_tests.svh](../../tb/tests/ddr_mc_refused_tests.svh) | `t_random`、`t_reset`、`t_refused` | スコアボード |
| [ddr_mc_perf_tests.svh](../../tb/tests/ddr_mc_perf_tests.svh) | `t_read_latency`、`t_both_directions` | 性能のモニタ |

項目が求めることのうち、ブロック全体のシミュレーションにないものは次のとおりです。

| 項目 | ここにないもの | ある場所 |
| --- | --- | --- |
| LIM-03 | 1 スロットだけの違反。検査のテストで行う | [D4](d4-rules.ja.md#テスト) の `ddr_rules_limits` |
| REF-01、REF-07 | 応答を操作して作る負債 8、8 間隔を超える遅れ、ピンでの制限の両側 | D4 の `ddr_rules_deadlines` と `ddr_rules_refresh`、スコアボードの自己テスト。初めの 2 つは、埋め込んだバグ `refresh_short_counter` と `top_refresh_after_debt` がブロックで示す |
| LIM-05 | 1 回の実行で、表のすべての制限値ちょうどの間隔 | `t_limits` の 1 回の実行は、20 の規則のうち 12 を制限値ちょうどで満たす必要がある。`t_bank_limits`、`t_rank_limits`、`t_refresh_limits` は、受け持つ行のすべてを満たす必要がある。MRS と ZQCL の前の TRP をちょうどで満たしたテストはない。ソフトウェアはそこまで詰めて送れない |

## 選んだこと

- C ドライバは手を加えずに DPI-C で動かします。ドライバの 3 つの関数は、SystemVerilog 側がエクスポートしたタスクを呼びます。タスクは APB エージェントの転送を始めるか待つかし、タスクが戻ると C の関数が続きます。もう 1 つの方法は、ドライバに手順の一覧を書かせ、あとでシーケンスに実行させるものでした。それではドライバが読んだ値に応じて動けず、チップで動くコードとも別のものになります。
- 立ち上げの長い待ち 2 つ（200 us と 500 us）は、テストが短くできます。ベンチの既定はそれぞれ 1 us で、-1 なら全部待ちます。
- 1 つ目の `ddr_rules` は PHY インターフェースに置きます。制限値と POSTPONE は、APB のアクセスが残したレジスタの値から取り、ブロックの内部の信号は使いません。受け取った値と違う値でブロックが動けば、制限の違反として現れます。2 つ目はピンに置き、制限値はデバイスのものです。
- STATUS.BUSY はポートに出ていません。そこで 1.4 節と 2.3 節の言葉どおりに、終わっていないバーストか待っている要求があるか、ソフトウェアのコマンドの途中かを、ポートから数えます。要求のないブロックのリフレッシュの規則に必要です。
- ソフトウェアは、DRAM をリセットするたびに、最初の有効化の前に 5.3 節の立ち上げを終えます（9.2#1）。そうしないときの動作は決まっていません（9#1）。そのため、ブロックを有効にするテストは、すべて先に DRAM を立ち上げます。レジスタのテストは、DRAM をリセットし、ブロックを無効にしたまま始まります。`t_software` は、DRAM が受け取れないコマンドも送るので、最後まで DRAM をリセットしておき、規則 `CMD_CKE` を切ります。ブロックを有効にすることはありません。どの実行も、PHY インターフェースで一度も見る対象がなかった規則を `UNUSED` の行に出します。
- `t_pins` は、PINS の 2 ビットの 12 通りの変化をすべて送ります（SW-01）。DRAM が禁じる変化があるので、終わるまで DRAM のモデルをピンから外しておき、そのあと電源投入から立ち上げ全体を行います。外している間だけ、両方の場所で `ddr_rules` の 3 つの規則 RESET_LOW、CKE_WAIT、CKE_DROP を切ります。根拠の 5.3 節は DRAM を立ち上げるソフトウェアへの決まりで、ピンに DRAM がなければ守る相手がいません。RESET_n が 1 のまま CKE が下がる変化が 1 つあるので、順序を工夫しても避けられません。テストは、DRAM を戻した直後と最後に、2 つの検査のすべてのスイッチを、始める前の値と比べます。
- `t_requests`（ORD-01）は MAX_PASS を 0 にします。ほかの値では、2 つの要求の順序が入れ替わっても許された追い越しかもしれず、外からは誤りと区別できません。
- テストは目標に向けて動きます。まだ出ていないバンク、ビット、制限値を選ぶか、そろうまで上限つきで続けます。目標の達成は、シードの運に頼りません。
- 9.2 節は、無効にしている間に必要な REFRESH をソフトウェアに送らせます。無効化で途中になった間隔も含みます。ピンの検査は誰が送ったかに関係なく数えるので、テストは送るべき数を数えています。
- 実際のデバイスの制限値では、5.7 節のすべての行が決め手になるわけではありません。TRC はどちらの速度でも TRAS と TRP の和に等しいので、TRC の誤りは現れません。そのため制限値のテストは、4.3 節の範囲から値をランダムに選びます。
- 読み出しが書き込みの列のどこに立つかが決まっていないとき、その間の追い越しは外から数えられません。そこで `t_passes` は、応答の済んだ書き込みを待たせ、そのあとから読み出しを送ります（5.5#6）。
- バーストの期限 20,000 サイクルは、ベンチが決めた値です。仕様書にこの上限はありません。
- C ドライバに埋め込んだバグは、項目 INIT-01 を検査に指定しています。ベンチのメッセージ `LATENCY` が見つけます。ホスト上のドライバのテストも見つけますが、これはシミュレーションではなく、数えるのはシミュレーションの報告だけです。

## 実行したもの

2026-12-28、Apple シリコンの Mac で、kirimasim 0.7.4 と UVM 2020.3.2 を使いました。同じ時間に、ほかのセッションもこの Mac を使っていました。

### 最初のリグレッション

コミット `cc43591` で `python3 scripts/dv.py regress --tag functional --jobs 4 --out <ディレクトリ>` を実行しました。

| 内容 | 結果 |
| --- | --- |
| シミュレーション | 105 件すべて合格。失敗も時間切れもなく、やり直しもない |
| テストと項目 | 37 項目に 46 のテスト。112 項目のうち 75 項目にはまだテストがなく、実行していない |
| シード | テストごとに 1 から n。n は項目表の数で、`t_random` が 10、`t_limits` が 5、`t_disable` が 4、ほかは 1 から 3。新しいシードは引いていない |
| 目標 | 44 のテストがそれぞれ 1 から 6 の目標を持ち、すべての実行ですべて達成した。性能のテスト 2 つは、目標の代わりに制限値を持つ |
| `ddr_rules` | どちらの場所でも報告なし。コマンドの間隔の制限のうち、ちょうどの値が一度も出なかったのは、MRS と ZQCL の前の TRP だけ |
| 性能 | PERF-01 は 14 サイクル（制限は 20）。PERF-03 は 957 サイクル（制限は 1280） |
| カバレッジ（ランナーが測る。目標は D6 まで決めない） | 行 901 のうち 898、分岐 568 のうち 565、トグル 16,772 のうち 15,867、covergroup 131 のうち 103、RTL の cover 70 のうち 17 |

ツールのまとめには、ソースに変更があると出ます。コミットにないファイルは、UVM ライブラリのディレクトリへのリンクだけでした。

`cc43591` のあと、`tb/ddr/` の DRAM のモデルと 2 つのモニタが変わりました。リグレッションは、この変更ではやり直していません。変更の入った `5d09fef` では、46 のテストをシード 1 で 1 回ずつ、カバレッジなしで実行しました。すべて合格し、目標もすべて達成しました。

### シードを増やした実行

目標は、運のよいシードだけでなく、どのシードでも達成する必要があります。`967f13a` に `0f5ac79` のテストを載せて、46 のテストをそれぞれシード 1 から 5 で、`t_pins`、`t_enable`、`t_rank_limits`、`t_apb_rules` は 1 から 8 で実行しました。242 件のうち 241 件が合格し、目標はすべて達成しました。これで分かるのは、およそ 5 シードに 1 回より多く外れる目標だけです。

失敗した 1 件は、シード 5 の `t_registers` です。DRAM をリセットしたままブロックを有効にしたところ、`ddr_rules` が、PHY インターフェースに間に合って出ていた REFRESH を見落としました。ここから 2 つのことが分かりました。検査は、リセット中の REFRESH を数えていませんでした。これは検査のセッションが直しました（Q-40）。もう 1 つは、テストが、誰も約束していないことを期待していたことです。ソフトウェアは最初の有効化の前に DRAM を立ち上げる決まりです（9.2#1、9#1）。`t_registers` と `t_field_limits` を、そのように直しました。この 2 つと `t_strobes`、`t_pins` は、`cc43591` と同じ内容のベンチで、シード 1 から 5 に合格しています。

それより前に、4 つのテストが、あるシードで目標を 1 つ外していました。`t_enable`（2）、`t_access`（2）、`t_rank_limits`（3）、`t_apb_rules`（5）です。どれも、目標に向けて動くように直しました。取り下げた目標はありません。

### 自己テスト

| 内容 | 結果 |
| --- | --- |
| `python3 tests/sims/run.py --only ddr_scoreboard` | 合格。162 の部分のうち、132 は記録した実行に誤りを埋め込んで報告を求め、30 は報告がないことを求める。求める報告の名前は 28 種類 |

このセッションが実行していないもの：D2 と D4 のシミュレーションを含む検査 `sims` の全体、これらのステップの検査で行う埋め込んだバグ、`formal`、`unr`、`trials`、Linux と CI。

## 実行時間

リグレッションは、4 ジョブで 23 分、プロセッサ時間で 31 分かかりました。その間、Mac の負荷は 70 から 160 でした。

| テスト | カバレッジを測った 1 回の実行の、最大のプロセッサ時間 |
| --- | --- |
| `t_refresh_load_2400` | 74 秒。カバレッジなしでは平均 60 秒 |
| `t_refresh_load` | 54 秒。カバレッジなしでは 44 秒 |
| `t_random`、`t_codes`、`t_data_slots`、`t_counters` | 33 から 41 秒。リフレッシュの間隔とバーストを選ぶシードによって変わる |
| `t_disable`、`t_lengths_between`、`t_refresh_idle`、`t_faw_over_enable`、`t_irq`、`t_lengths`、`t_axi_rules`、`t_enable_long`、`t_refresh_urgent` | 26 から 31 秒 |
| ほかの 31 のテスト | 5 から 22 秒 |

負荷のテスト 2 つは、REF-07 が求めるデバイスの 12 間隔を実行するので、短くしていません。タグは `functional` だけなので、プッシュのたびには動きません。CI がプッシュのたびに実行するタグ `smoke` には、`t_reset_values`、`t_start_1600`、`t_write_read` があり、それぞれ 5 から 6 秒です。ベンチの 1 サイクルは、トラフィックがあってもなくても、約 1.4 ms のプロセッサ時間を使います。

## 埋め込んだバグ

### 設計に埋め込んだもの

`rtl/` に埋め込んだ 37 のバグを、その場所をねらうテストで 1 つずつ試しました。どれも D2 のシミュレーションのために作ったものです。ベンチでは RTL のアサーションも動いていて、その報告は、ベンチの力を示しません。そこで、誰が報告したかを分けて数えました。ベンチ自身とは、`ddr_rules`、スコアボード、テスト、モデル、AXI4 と APB のインターフェースのアサーションです。

| 見つけたもの | バグ |
| --- | --- |
| ベンチが見つけ、RTL のアサーションの報告はない、11 | `axi_long_read_short`、`axi_response_before_data`、`axi_strobe_lost`、`axi_write_order`、`dfi_act_bit16`、`dfi_enable_after_reset`、`init_wait_short`、`sched_opens_before_refresh`、`top_open_write_waits`、`top_refresh_after_debt`、`top_write_error_lost` |
| ベンチと、RTL のアサーションの両方、23 | `axi_wready_early`、`bank_trc_lost`、`bank_wait_hidden`、`errlog_clear_ignored`、`fifo_overwrite`、`limits_faw_phase`、`limits_lost_at_rest`、`map_bank_or`、`queue_read_passes_write`、`queue_slot_changed`、`queue_slot_port`、`refresh_debt_after_command`、`refresh_edge_lost`、`refresh_short_counter`、`refresh_wanted_early`、`regs_clear_wins`、`sched_column_lost`、`sched_one_pass_more`、`sched_pass_one_way`、`sched_refresh_late`、`sched_rest_short`、`stats_clear_partial`、`stats_reset_one` |
| RTL のアサーションだけ、1 | `top_twtr_short`。`t_turn_over_enable` で見つかる。TWTR_L が 15 のとき、WRITE のあとに READ が十分に詰まって出ることがなかった。`t_rank_limits` のシード 1 から 3 でも出ていない |
| どれも見つけない、2 | `axi_turn_lost` と `limits_window_hidden` |

見逃しから分かること：

- `axi_turn_lost` は、バーストを長く待たせます。仕様書にその上限はなく、スコアボードの期限 20,000 サイクルにも届きませんでした。D2 の `ddr_mc_edges` が見つけます。
- `limits_window_hidden` は、無効化と有効化の間にソフトウェアが TFAW を短くしたときに現れます。この変更を求める LIM-06 は D6 の項目です。D2 の `mc_waits` とプロパティ `ap_exact` が見つけます。
- `top_twtr_short` は、範囲の端の制限値で現れます。これも LIM-06 にあります。
- `regs_clear_wins` を `t_irq` と `t_events` が、`sched_rest_short` をシード 1 から 4 の `t_disable` が見逃しました。`t_refused` と `t_random` が、タイミングの偶然で見つけます。この場所をねらう項目 ACC-01 と EN-05 は D6 のものです。
- `axi_write_order` は、`t_random` と `t_read_after_write` が見逃しました。順序の入れ替わりが、許された追い越しかもしれないためです。MAX_PASS が 0 の `t_requests` だけが見つけます。
- `axi_strobe_lost` は、初めは `t_random` だけが見つけました。その項目のテスト `t_strobes` は、ラインの各バイトを 1 つずつ残すようになり、このバグを見つけます。

37 個すべての最初の実行はシード 1 で、`0f5ac79` のテストと、`257a45a` の検査とモデルを使いました。`axi_strobe_lost`、`axi_turn_lost`、`limits_window_hidden`、`regs_clear_wins`、`sched_rest_short`、`top_twtr_short` は、`cc43591` でもう一度、最大 4 シードと、より多くのテストで実行しました。

### ベンチに埋め込んだもの

23 のバグすべてを、`cc43591` で見つけました。コマンドは `python3 scripts/mutate.py --only <名前>` です。

| バグ | 壊すもの | 見つけたもの |
| --- | --- | --- |
| 19 個の `scb_*` | スコアボードの制限が 1 サイクルか 1 要求だけ甘い、または覚えておくべきことを忘れる | 自己テスト `ddr_scoreboard` の、そこをねらう部分 |
| `perf_latency_from_last` | 性能のモニタが 1 サイクル多く数える | 同じ |
| `driver_cwl_high` | C ドライバが、モードレジスタと違う CWL を書く | INIT-01 のテストの `LATENCY` |
| `top_cke_late`、`top_cke_twice` | CKE が遅れる、または 2 度変わる | `t_pins` |

## このベンチが見つけた設計の不具合

`t_faw_over_enable` は最初の実行で失敗しました。TFAW が 63、TRCD が 5、TRRD_L が 5 から 7 のとき、無効化とすぐあとの有効化をはさんで、5 つ目の ACTIVATE が最初の ACTIVATE の 62 クロック後に出ました。5.7 節に、無効化についての例外はありません。2 つの `ddr_rules` がどちらも報告し、テスト自身も同じ間隔を数えています。D2 のセッションが[修正し](d2-rtl.ja.md#d5-のベンチが見つけた不具合)、元の不具合は埋め込んだバグ `limits_lost_at_rest` になりました。

修正のあと、`t_faw_over_enable` と `t_turn_over_enable` はそれぞれ 8 シードで合格しました。TFAW が 63 のときの最小の間隔は 64 クロックです。向きの切り替えでは、WRITE から READ の最小が 60 クロック（制限は 39）、READ から WRITE の最小が 63 クロック（制限は 31）です。

## 仕様書への質問

このセッションの 6 つの質問は [質問一覧](questions.ja.md) の Q-26 から Q-31 で、回答済みです。Q-38 は D4 のレビューから出ました。スコアボードは回答のとおりに判定します。

## このセッションが見たもの

このセッションの文脈は、何度か要約に置き換わりました。次の一覧は、自分の記録にあるコマンドからファイル名を探して作りました。

開いていないもの：`rtl/mc_*.sv` と `rtl/ddr_mc.sv` の RTL、`tests/sims/mc/` にある D2 のベンチ、D2 のレビューの依頼、`docs/notes/d0-trials/`。D2 のレビューと、D2 の記録にある修正の表は、`limits_window_hidden` という名前を検索したときに 1 行ずつ見えた。

求めずに見えたもの（元のリポジトリから）：

- `CLAUDE.md`、`AGENTS.md`、`HANDOFF.md` のいくつかの版。`HANDOFF.md` には D2 とそのレビューの要約がある
- git の状態。変更されたファイルの名前（`rtl/ddr_mc.sv` と `tests/sims/mc/` のファイルを含む）と、コミットの 1 行目
- プロセスの一覧に出た、ほかのセッションのコマンドライン。その中に `tests/sims/mc/` のベンチの一部があった。使っていない

開いたもの：

- 仕様書、項目表、計画
- `sims_ddr_mc.py`。RTL のシミュレーションの名前がある。ベンチの登録の仕方を見るために開いた
- パッチ `bank_trc_lost`、`axi_long_read_short`、`axi_write_order`、`limits_window_hidden`。それぞれ RTL の数行が見える。テストがこれらのバグを見逃したあとに開いた
- D2 の記録のうち、上の不具合についての節。修正のあとに開いた
- D3 と D4 の記録、D3 のレビューにある D5 への注意、D4 のレビュー
- エージェント、`ddr_rules` とそのパッケージとモニタ、`tb/ddr/` のインターフェースとパッケージ。ベンチがつなぐもの。PHY と DRAM のモデルについては、テストが尋ねたり変えたりできるものと、そのメッセージ

このセッションは、リセット中のコマンドを `ddr_rules` がどう扱うかを、関数 3 つといくつかの信号の名前とともに、D2 のセッションへの連絡に 1 度書きました。D2 のセッションはこれらのファイルを見ない決まりです。以後、このような内容は、D2 のセッションが読まずに渡すファイルに書きます。

設計に埋め込んだバグは、最初の数行で何を壊すかも述べています。誰がバグを報告したかを調べるときに、この名前と、RTL のアサーションのメッセージを読みました。

## 未確認

| 内容 | 確かめ方 |
| --- | --- |
| ベンチ全体。まだ誰もレビューしていない | 別のセッションによるレビュー |
| まれにしか外れない目標。5 シードでは分からない | 新しいシードを使う D6 の夜間リグレッション |
| このベンチが見逃した、または偶然に見つけたバグの場所：LIM-06、ACC-01、EN-05 | D6 でそのテストを書き、同じバグをもう一度実行する |
| 長い待ち 2 つを全部待つ立ち上げ | `power_up_ns` を -1 にして `t_start_1600` を 1 回 |
| 8 以外の QDEPTH | 別の QDEPTH のビルドを足す |
| ブロック自身でのリフレッシュの負債の飽和 | TREFI を TRFC / 4 + 40 より小さくし、十分に長く動かすテスト。今は自己テストだけが示している |
| 2 の 32 乗を越えるカウンタ | カウンタの値を外から与えるテスト |
| 7.2 節の残り 4 つの値、カバレッジの目標、長いランダムな実行 | D6 |
| kirimasim 0.7.4 の内部エラー `SIR verifier: foreign objects: empty or duplicate reflected name`。macOS の 0.7.5 でも起きる。ビルドが止まる。条件は 2 つ。`context` を付けた `import "DPI-C"` が設計のどこかにあること（呼ばなくてもよい）と、`localparam` のアンパック配列を持つクラスのメソッドが、変数の添字でその配列を読むこと | [issue 460](https://github.com/kurochan001/kirimasim/issues/460) として報告済み。縮めて 0.7.5 で試したのは D2 のセッション。Linux では試していない。ベンチでは、クラスの普通の変数を使っている。`const static` の配列や、パッケージの `localparam` にした配列でもビルドできる。直ったリリースで、issue の縮めたファイルをビルドする |
| Linux と、CI での実行 | メンテナの指示のあとに push |
