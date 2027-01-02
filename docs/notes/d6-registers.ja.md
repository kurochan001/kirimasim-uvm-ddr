# 段階 D6 の記録：レジスタ、有効化、立ち上げ、パラメータ

[English](d6-registers.md) · 英語版が正です。違いがあるときは英語版に従います。

確認した環境：kirimasim 0.7.5、UVM 2020.3.2。

[計画のブック](../../vplan/ddr_mc_plan.xlsx)のタスク T-19 の記録です。対象は優先度 2 と 3 の 24 項目で、レジスタ、割り込み、エラーログ、カウンタ、有効化、リセット、ソフトウェアのコマンド、立ち上げ、キューの深さを扱います。1 つのセッションが、[D5 のベンチ](d5-bench.ja.md)の上にテストを書きました。このセッションは RTL、モデル、検査を読みましたが、どれも変更していません。

24 項目のすべてにテストかシミュレーションがあり、すべて合格します。ブロックの機能の不具合は見つかりませんでした。エラーメッセージについての指摘が 1 つあり、直しました（[テストで分かったこと](#テストで分かったこと)）。

## テスト

目標が 1 つでも起きなければ、テストはエラーで終わります。目標は、項目の「網羅すること」の列です。多くのテストは、1 つの事象を別の事象に対して、回ごとに 1 サイクルずつずらします。実際の間隔をポートで測って補正し、測った間隔に応じて各回を判定します。そのため、運のよいシードに頼りません。

| テスト | 項目 | 内容 |
| --- | --- | --- |
| `t_access_cycle` | APB-02 | 書き込みはアクセスの次のサイクルから効き、読み出しはアクセスのサイクルの値を返す。最後のエッジがリセットのエッジと重なった書き込みは、何も変えない |
| `t_set_and_clear` | ACC-01 | INT_STATUS の各ビットについて、1 の書き込みを、ビットを立てる事象に対してずらす。REF_LATE は、2027-01-02 の[カバレッジのレビュー](d6-unreached.ja.md#cover)まで抜けていた |
| `t_reserved_bits` | ACC-02 | 全レジスタの予約ビットに 1 を書く |
| `t_refused_settings` | ACC-03 | 有効な間と BUSY の間に設定を書く。正しい値と一緒に、1 つのフィールドだけ誤った値も書く。何も変わらない |
| `t_no_action` | ACC-04 | SW_CMD、STAT_CLEAR、INT_STATUS、ERR_INFO への拒否された書き込みは、何の動作も起こさない |
| `t_log_kept` | LOG-02、LOG-03 | 最初のエラーのあとに続くエラーと、VALID だけ、OVERFLOW だけのクリア |
| `t_log_same_cycle` | LOG-04、LOG-05 | VALID のクリアと新しいエラーの前後関係と、同じサイクルに起きた読み出しと書き込みのエラー |
| `t_idle_and_enable` | INT-03、EN-02 | 有効な間は INT_STATUS.IDLE が 0 のまま。有効にしても、カウンタとログは変わらない |
| `t_count_and_clear` | STAT-04 | STAT_CLEAR への書き込みを、各種類のコマンドに対してずらす |
| `t_count_wrap` | STAT-03 | 5 つのカウンタを 0xFFFF_FFFE にして、それぞれ 0 に戻るところを越えさせる |
| `t_late_address` | EN-04 | 無効化のエッジの 3 サイクル前から 3 サイクル後までの各サイクルで、新しいバーストを始める |
| `t_end_of_work` | EN-05 | 負債が 0、1、4、7 のときに無効にする。それぞれ、全バンクが開いた状態、1 つだけ開いた状態、すべて閉じた状態で行う。さらに、TRC が最後まで残る場合と、長く休んだあとの場合 |
| `t_slow_manager` | EN-08 | 256 ビートのバーストを 10 周期より長く止めたまま無効にする。書き込みで 1 回、読み出しで 1 回 |
| `t_reset_during` | RST-02 | 作業中の 8 つの状態で、それぞれ 1 エッジのリセットをかける。狙った状態だったことを、リセットのエッジのサイクルを見て確かめる |
| `t_software_wait` | SW-03、SW-04 | WAIT が 0、1、2、255、256、4095 のソフトウェアのコマンド。そのあと、TRFC より近い 2 つの REFRESH |
| `t_full_start_1600`、`t_full_start_2400` | INIT-03 | C ドライバが 200 us と 500 us を省略せずに待つ |
| `t_full_queue` | PAR-01 | ビルドの深さどおりに、キューのすべての場所を埋める |

次の 3 項目は、`tb/sim.toml` のテスト以外で示します。

| 項目 | 示すもの | 内容 |
| --- | --- | --- |
| INIT-04 | シミュレーション `driver_mistakes` と、D4 の `ddr_rules_start` | [誤りを入れたドライバ](#誤りを入れたドライバ)を参照 |
| INIT-05 | D4 のシミュレーション `ddr_phy` と `ddr_phy_2400` | CL と CWL の 90 組すべてに、50 バーストずつ。モードレジスタの符号は自前で作り、ピンのスロットとデータを比べる。各 CL、各 CWL、4 で割った各余りが出たことも確かめる。足りないものはなかったので、新しいテストは書いていない |
| PAR-02 | ビルド `ddr_mc_q0`、`ddr_mc_q3`、`ddr_mc_q17` | QDEPTH を示すメッセージを出して、エラボレーションで止まらなければならない |

新しいランナー [sims.py](../../regress/runners/sims.py) を使うと、項目から `tests/sims` のシミュレーションを指定できます。

### 誤りを入れたドライバ

`driver_mistakes` は、ベンチ全体の中で DRAM を立ち上げます。C ドライバには手を加えず、ドライバを動かす側が 1 回の実行に 1 つだけ誤りを入れます。どの報告がその誤りを示すかを実行ごとに宣言し、ほかの報告が出ても、宣言した報告が欠けても、エラーにします。

| 誤り | 報告するもの |
| --- | --- |
| MR5 を省く、または MR1 と MR2 を入れ替える | 2 つの検査と DRAM のモデル |
| ZQCL を省く | PHY インターフェースの検査が、有効化のときに報告 |
| A10 が 0 の ZQCL | 2 つの検査と DRAM のモデル |
| MR0 に、もう一方の速度の CL を書く | 2 つの検査と、LAT との比較 |
| RESET_n、CKE、TXPR、TMOD のどれかが 1 サイクル短い | 2 つの検査 |
| TZQINIT の 1 サイクル前に有効にする | PHY インターフェースの検査 |
| MRS と MRS の間で CKE を下げる | 2 つの検査と DRAM のモデル |
| CKE が上がる前にコマンドを出す | 2 つの検査と DRAM のモデル |
| MR0、MR2、MR6 を書き直す。同じ値の場合と、先に誤った値を書いた場合 | 何も報告されないのが正しい。4 ラインを読み戻す |

ブロックがコマンドを出すのは位相 0 だけで、間隔は 3 サイクル以上空きます。そのため、項目が挙げる誤りの一部は、ドライバからは作れません。残りは `ddr_rules_start` で、合成したドライバが作ります。1 クロックだけ短い待ち、書き直した MRS のあとも含む TMRD、TDLLK だけの違反、CKE が上がるエッジに重なるコマンド、CK の安定期間の不足です。

## 選んだこと

| 選んだこと | 理由 |
| --- | --- |
| `t_end_of_work` は負債を 2 通りの方法で増やす。1 つのバンクの 4 つの行に要求を出し続ける方法と、開いたバンクがない場合に TRFC をリフレッシュ周期より長くする方法 | 待っている要求がなくなると、ブロックはすぐにリフレッシュする。ほかのトラフィックでは、負債が早く消えてしまう |
| カウンタの値は、2 つのエッジの間に `force` で入れる。`mc_stats` のプロパティは 1 エッジだけ止める。スコアボードと STAT_CYCLES の検査には同じ値を渡す | 実際に数えて上限に届かせるには、何時間ものシミュレーションが要る |
| `t_software_wait` は、2 つのコマンドの間だけ両方の検査で TRFC を切り、そのあと元に戻す | SW-04 は、制限を破るコマンドを求めている |
| `t_full_queue` は、設計の中の深さではなく、ビルドで指定した深さと比べる | 設計の中の深さと比べると、キューが浅く作られていても一致してしまう |
| [sim.py](../../scripts/sim.py) の `refusal()` は、失敗すべきビルドのエラーをすべて表示させる | QDEPTH が 0 のとき、ブロックのメッセージは 40 個のエラーの最後に出る。kirimasim が表示するのは 20 個まで |

## 実行したもの

すべて macOS（Apple シリコン）で、同時に 4 つまで実行しました。

| 対象 | 結果 |
| --- | --- |
| 上の各テスト。シード 1〜5 | 90 回すべて合格 |
| QDEPTH が 4 と 16 のビルドで、`t_write_read`、REF-01 の 3 つのテスト、`t_full_queue` | シード 1 で、10 回すべて合格 |
| QDEPTH が 0、3、17 の 3 つのビルド | どれもメッセージを出して止まる |
| `driver_mistakes`、`ddr_scoreboard`、`ddr_phy`、`ddr_phy_2400`、`ddr_rules_start` | すべて合格 |
| スコアボード、基本のテスト、トップを変えたあとの D5 のテスト。`t_random`、`t_reset`、`t_disable`、`t_software`、`t_counters` はシード 1 と 2、`t_start_1600` と `t_start_2400` はシード 1 | 12 回すべて合格 |
| スクリプトの単体テスト | 397 個。そのうち 1 つが、項目にまだテストの名前がない 25 個のパッチについて失敗する（[未確認](#未確認)を参照）。ほかはすべて合格 |

1 回の実行のプロセッサ時間（秒）。シード 1〜5 の範囲です。

| テスト | 最小 | 最大 |
| --- | --- | --- |
| `t_access_cycle` | 7.6 | 8.8 |
| `t_set_and_clear` | 3.6 | 4.1 |
| `t_reserved_bits` | 2.9 | 3.4 |
| `t_refused_settings` | 3.2 | 4.2 |
| `t_no_action` | 3.9 | 4.5 |
| `t_log_kept` | 3.9 | 4.3 |
| `t_log_same_cycle` | 3.0 | 3.8 |
| `t_idle_and_enable` | 4.8 | 5.7 |
| `t_count_and_clear` | 9.3 | 10.5 |
| `t_late_address` | 3.6 | 3.7 |
| `t_end_of_work` | 25.9 | 31.2 |
| `t_slow_manager` | 9.5 | 10.2 |
| `t_software_wait` | 10.2 | 11.9 |
| `t_reset_during` | 15.8 | 18.7 |
| `t_count_wrap` | 4.5 | 4.7 |
| `t_full_queue` | 5.8 | 7.0 |
| `t_full_start_1600` | 82.3 | 84.5 |
| `t_full_start_2400` | 98.5 | 120.1 |

`driver_mistakes` は、14 回の実行で約 50 秒かかります。省略なしの立ち上げの 2 つは 60 秒を超えるので、機能リグレッションだけで実行します。

## 埋め込んだバグ

新しい検査のそれぞれに、それが見つけるバグを 1 つ以上用意しました。表の ID は、テスト自身が出したものです。多くのバグは、スコアボード、検査、プロパティのどれかも報告しました。

| パッチ | 項目 | 見つけたもの | シード | ID |
| --- | --- | --- | --- | --- |
| `regs_clear_wins` | ACC-01 | `t_set_and_clear` | 1〜5 のすべて | REG_VALUE |
| `regs_idle_clear_wins` | ACC-01 | `t_set_and_clear` | 1〜5 のすべて | REG_VALUE |
| `regs_late_clear_wins`、2027-01-02 から | ACC-01 | `t_set_and_clear` | 1 | REG_VALUE |
| `regs_write_beats_reset` | APB-02 | `t_access_cycle` | 1、2 | REG_VALUE |
| `regs_debt_late` | APB-02 | `t_access_cycle` | 1、2 | DEBT_CYCLE |
| `regs_reserved_refused` | ACC-02 | `t_reserved_bits` | 1、2 | REG_REFUSED |
| `regs_busy_of_setup` | ACC-03 | `t_refused_settings` | 1、2 | REG_REFUSED |
| `regs_refused_changes_trcd` | ACC-03 | `t_refused_settings` | 1、2 | REG_VALUE |
| `regs_refused_clears_counters` | ACC-04 | `t_no_action` | 1、2 | REG_VALUE |
| `regs_refused_sends_command` | ACC-04 | `t_no_action` | 1、2 | ACTION |
| `errlog_overflow_once` | LOG-02 | `t_log_kept` | 1、2 | REG_VALUE |
| `regs_valid_clears_overflow` | LOG-03 | `t_log_kept` | 1、2 | REG_VALUE |
| `errlog_clear_ignored` | LOG-04 | `t_log_same_cycle` | 1、2 | REG_VALUE |
| `errlog_write_first` | LOG-05 | `t_log_same_cycle` | 1、2 | REG_VALUE |
| `top_idle_while_enabled` | INT-03 | `t_idle_and_enable` | 1、2 | IDLE_ENABLED |
| `top_enable_clears_counters` | EN-02 | `t_idle_and_enable` | 1、2 | REG_VALUE |
| `stats_count_beats_clear` | STAT-04 | `t_count_and_clear` | 1、2 | COUNT_CLEAR |
| `stats_clear_partial` | STAT-04 | `t_count_and_clear` | 1、2 | COUNT_CLEAR |
| `stats_busy_saturates`、`stats_act_saturates` | STAT-03 | `t_count_wrap` | 1〜3 のすべて | COUNT_WRAP |
| `axi_address_late` | EN-04 | `t_late_address` | 1〜5 のすべて | LATE_ADDRESS |
| `sched_rest_short` | EN-05 | `t_end_of_work` | 1〜5 のすべて | END_EARLY |
| `sched_rest_no_trc` | EN-05 | `t_end_of_work` | 1〜5 のすべて | END_EARLY |
| `refresh_end_unpaid` | EN-05 | `t_end_of_work` | 1〜5 のすべて | END_DEBT |
| `refresh_stops_at_disable` | EN-08 | `t_slow_manager` | 1〜3 のすべて | END_DEBT |
| `axi_response_after_reset` | RST-02 | `t_reset_during` | 1〜3 のすべて | AFTER_RESET |
| `dfi_enable_after_reset` | RST-02 | `t_reset_during` | 1〜3 のすべて | AFTER_RESET |
| `init_busy_over_reset` | RST-02 | `t_reset_during` | 1〜3 のすべて | REG_VALUE |
| `init_wait_short` | SW-03 | `t_software_wait` | 1、2 | SW_BUSY、SW_DISTANCE |
| `init_refresh_once` | SW-04 | `t_software_wait` | 1、2 | SW_SENT |
| `top_depth_cut` | PAR-01 | QDEPTH が 16 の `t_full_queue` | 1 | GOAL_OPEN |
| `driver_cke_short` | INIT-03 | `t_full_start_1600` | 1 | START_TIME |
| `checks_cl_unseen`、`checks_tmod_short` | INIT-04 | `driver_mistakes` | シードは 1 つだけ | 報告が欠ける |

- `regs_clear_wins` と `sched_rest_short` は、D5 では偶然にしか見つかりませんでした。ACC-01 と EN-05 のテストは、試したすべてのシードで見つけます。
- `regs_clear_wins`、`errlog_clear_ignored`、`stats_clear_partial`、`sched_rest_short`、`init_wait_short`、`dfi_enable_after_reset` は以前からあるパッチです。先頭の行には RTL のシミュレーションの名前があり、そのまま残しています。
- PAR-02 のパッチは作れません。ビルドのエラーは、バグの報告として数えない決まりだからです。代わりに手作業で、ブロックの検査を消した場合と、上限と下限を誤らせた場合を試しました。どちらもランナーが報告します。

表のパッチは 33 個で、そのうち 27 個が新しいものです。「シード」の列は、テストを書いている間に試したシードです。試したシードでは、すべてバグが見つかりました。`c807c84` では、`top_depth_cut` より上の 29 個を、シード 1 の `scripts/mutate.py --tests <テスト> --only <パッチ>` でもう一度検出しました。`top_depth_cut` と `driver_cke_short` は、コピーに埋め込んで手作業で実行しました。最後の 2 つは `scripts/mutate.py --only checks_cl_unseen checks_tmod_short` で検出しました。

## テストで分かったこと

- ブロックの機能、モデル、検査のどれにも、不具合は見つかりませんでした。
- QDEPTH が 0 のとき、8 章が求めるとおり、エラボレーションは止まります。ただし、QDEPTH を示すメッセージは、幅についての 39 個のエラーのあとに出ます。kirimasim が既定で表示するのは 20 個までです。3 と 17 では、このメッセージだけが出ます。D2 のセッションがこれを直し、0 のときもこのメッセージだけが出るようになりました。
- このブロックは、無効化のエッジの次のサイクルにアドレスを受け取りません。5.1 節は受け取ることも許しています。そのため、EN-04 の「ブロックが許すなら」という部分は、この設計では起きません。`t_late_address` はその回数を表示し、値は 0 です。
- 仕様書への質問はありません。

## 未確認

| 内容 | 確かめ方 |
| --- | --- |
| Linux での新しいテスト | 項目表にテストの名前が入ったあとの CI |
| QDEPTH が 4 と 16 での ORD-05 のテスト。D6 の別のセッションが書いている。ここでは `t_full_queue` で代用した | PAR-01 の 2 つのテストの行に加えて実行する |
| 項目表を通した、新しいバグの検出。表に名前が入る前は、テストを直接指定して試した | 検査 `mutants`。項目表にテストの名前が入ったので、パッチごとに項目を動かす |
| まれにしか外れない目標。5 シードでは分からない | 新しいシードを使う夜間リグレッション |
| 立ち上げが短すぎるときの `t_full_start_2400` の測定。`driver_mistakes` は DDR4-1600 だけで動く | `t_driver_mistake` をもう一方の速度で実行する |
| スコアボード、基本のテスト、トップを変えたあとの、D5 の残りのテスト | 機能リグレッション |
| コードカバレッジを有効にした、新しいテスト | カバレッジつきのリグレッション |
