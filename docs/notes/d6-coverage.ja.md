# 段階 D6 の記録：項目表のカバーグループとアサーション

[English](d6-coverage.md) · 英語版が正です。違いがあるときは英語版に従います。

確認した環境：kirimasim 0.7.5、UVM 2020.3.2。

D6 のうち、方法が covergroup の 11 項目（優先度 2 と 3）と、assertion の 9 項目を扱います。計画のタスク T-21 と T-18 です。ランダムなトラフィック、レジスタ、そのほかの項目は、別のセッションの担当です。ベンチは [D5](d5-bench.ja.md) のものを使います。

## 仕組み

| 部品 | 役割 |
| --- | --- |
| [ddr_mc_coverage.svh](../../tb/env/ddr_mc_coverage.svh) | カバーグループ。スコアボードと同じく全ポートの記録をサイクルごとに受け取り、プローブから STATUS.REF_DEBT と STATUS.BUSY も受け取る |
| [ddr_mc_distances.svh](../../tb/env/ddr_mc_distances.svh) | 5.7 節の表の各行について、先のコマンドからの間隔と、どの行が単独でコマンドを待たせたかを求める |
| [ddr_mc_port_rules.sv](../../tb/env/ddr_mc_port_rules.sv) | アサーションと、その cover。STATUS.BUSY、STATUS.REF_DEBT、コマンドの 4 つのカウンタのほかは、ポートだけを見る |
| [ddr_mc_d6_coverage_tests.svh](../../tb/tests/ddr_mc_d6_coverage_tests.svh) | D5 のテストで埋まらないものを狙うテスト |
| [ddr_mc_mode_sw.svh](../../tb/tests/ddr_mc_mode_sw.svh) | MR0 と MR2 を別の値にして DRAM を立ち上げるための、C ドライバを動かす側 |

どれも、このベンチのすべてのテストで働きます。カバーグループの名前は、`cg_acc_05` のように項目の ID から付けました。アサーションのラベルは `ap_` で始まり、対になる cover は同じ名前で `cp_` から始まります。

### 各項目を示すもの

回帰の全実行のカバレッジを、ランナー `evidence.py` が判定します。カバーグループは、1 つのビルドですべてのビンに届けば合格です。アサーションは、どの実行でも破れず、対になる cover が成立していれば合格です。

| 項目 | カバーグループ、またはアサーションと cover | 専用のテスト |
| --- | --- | --- |
| ACC-05 | `cg_acc_05`、`cg_acc_05_unlisted` | - |
| EN-09 | `cg_en_09`、`cg_en_09_debt` | - |
| AXI-12 | `cg_axi_12`、`cg_axi_12_rows`、`cg_axi_12_strobes` | - |
| PHY-06 | `cg_phy_06` | `t_latencies` |
| MAP-03 | `cg_map_03`、`cg_map_03_bits` | - |
| ORD-07 | `cg_ord_07` | - |
| CMD-07 | `cg_cmd_07_count`、`cg_cmd_07_kind`、`cg_cmd_07_bank` | - |
| LIM-08 | `cg_lim_08` | `t_limit_phases_2400` |
| LIM-09 | `cg_lim_09` | `t_limit_phases` |
| REF-09 | `cg_ref_09`、`cg_ref_09_banks` | `t_refresh_states` |
| BAD-03 | `cg_bad_03`、`cg_bad_03_length` | - |
| RST-03 | `ap_reset_outputs` と 13 個の `cp_reset_*` | `t_reset_outputs` |
| RST-04 | `ap_controls_known`、`cp_controls_known_x` | `t_unwritten_line` |
| EN-06 | `ap_busy_with_work`、`ap_busy_falls` と 5 個の `cp_busy_*` | - |
| EN-07 | `ap_quiet`、`cp_quiet_until_reset` | `t_long_idle` |
| AXI-09 | `ap_eight_reads`、`ap_eight_writes`、`cp_eight_reads`、`cp_eight_writes` | - |
| CMD-03 | `ap_no_row_in_vain`、`cp_no_row_in_vain_shut` | - |
| LIM-04 | ピンの側の `ddr_rules`。ちょうど制限値の間隔だった回数も数えている | `t_pin_limits`、`t_pin_limits_2400` |
| REF-04 | `ap_urgent_first`、`cp_urgent_first_waits` | - |
| STAT-02 | `ap_count_near`、`ap_refreshes_apart` と 4 個の `cp_count_*` | - |

`ddr_rules` はラベルの付いたアサーションではないので、`evidence.py` では指定できません。そのため LIM-04 にはテストを用意しました。ピンでちょうどにならなかった制限が残ると、テストはエラーで終わります。

### テスト

| テスト | 内容 |
| --- | --- |
| `t_limit_phases`、`t_limit_phases_2400` | 5.7 節の各行が、制限値を 4 で割った余りのそれぞれと、どのフェーズからでも、ちょうどの間隔になるまで制限を変え続ける。数えるのは、ほかの行に待たされていないコマンドだけ。続いて各行を、ちょうど、1 つ上、2 か 3 上、それより上の間隔で通す |
| `t_pin_limits`、`t_pin_limits_2400` | デバイスの制限のまま、どの制限もピンでちょうどになるまでトラフィックを流す |
| `t_latencies` | CL と CWL を 9 から 12 まで変えて DRAM を 4 回立ち上げ、奇数の制限でトラフィックを流す。続いて、CL 24 と CWL 16、CL 22 と CWL 18 でも立ち上げる |
| `t_refresh_states` | POSTPONE を 6 と 7 にし、1 つのバンクに読み出しだけ、書き込みだけ、両方を送り、負債 7 と 8 からリフレッシュが出るまで続ける。最後に、1 回の TRFC の間にブロックの間隔が 2 回終わるようにして、トラフィックなしで負債を 8 まで増やす |
| `t_reset_outputs` | 出力がリセット後と違う値のときにブロックをリセットする。13 の出力すべてで起きるまで繰り返す |
| `t_unwritten_line` | 誰も書いていない 8 本のラインを、ほかのバーストの間に読む |
| `t_long_idle` | DRAM を立ち上げ、10 間隔より長く無効のままにし、DRAM をリセットして立ち上げ直す |

目標はカバーグループの数から取り、届くまで続けます。回数には上限があります。

## 選んだこと

- ACC-05：理由が 1 つだけのアクセスを数えます。レジスタのないオフセットにはアクセス種別がないので、`cg_acc_05_unlisted` は方向だけを見ます。
- EN-09：CTRL.ENABLE を 0 にするアクセスのサイクルの状態です。
- AXI-12：ブロックが実行するバーストだけを数えます。行の比較では、アドレスの来た順にバーストを並べ、同じサイクルなら読み出しを先とします。
- MAP-03：メモリの大きさに応じて実在するビットだけを数えます。残りのビットが 0 であることは、スコアボードが判定します（`SCB_COMMAND`）。
- ORD-07：要求を、待ち始めた順に並べます。同じラインへの要求のうち、直前のものと比べます。
- CMD-07：要求が待ち始めた時点のバンクの状態です。
- LIM-08：1 つの行に先のコマンドがいくつもあるときは、制限が最後に終わるものと比べます。制限値は、そのコマンドの時点のものです（5.7#23）。
- LIM-09：その行だけがちょうどのときに限って数えます。ほかの行も同時にちょうどだと、1 スロットの誤りが隠れるためです。
- REF-09：負債が減るエッジの直前の値と、そのリフレッシュのための PRECHARGE より前のバンクの状態です。
- BAD-03：理由が 1 つだけのバーストを、その理由で数えます。「アドレスとほかの理由」は独立したビンです。それ以外で理由が 2 つあるものは、長さだけを数えます。
- コマンドは、DRAM の RESET_n と CKE が 1 の間だけ数えます。`t_software` はリセット中の DRAM にあらゆるコードを送りますが、これはコマンドの組とは言えません。
- 立ち上げの手順 6 より後に、モードレジスタを書くテストはありません（Q-23）。PRECHARGE から「MRS、ZQCL」の行では、ソフトウェアが ZQCL を送ります。
- STAT-02：`ap_refreshes_apart` の最初の版は、どんな場合にも 16 サイクルを求めていて、`t_software` で失敗しました。このテストは、リセット中の DRAM に待ちなしで REFRESH のコードを送ります。5.2#5 はこれを許しているので、誤っていたのは設計ではなくアサーションです。
- STAT-02：`cp_count_refreshes` の最初の版は、16 サイクル以上の間隔をすべて数えていました。`ddr_mc_port_rules` だけを動かし、REFRESH を 2 つ送って確かめました。間隔が 15 サイクルならアサーションが失敗し、16 なら cover が成立し、17 と 64 では成立しません。16 サイクルでも、途中で CKE が 0 になると成立しません。READ、WRITE、ACTIVATE の cover は、連続する 2 サイクルで成立し、間に 1 サイクル空くと成立しません。
- STAT-02：`t_count_wrap`（STAT-03）はカウンタを FFFF_FFFE に書き換えます。`ap_count_near` は、この飛びを数え間違いと見なしていました。いまはベンチが書き換えた値を規則に伝え、規則はそこから判定を続けます。使うのはベンチが伝えた値で、カウンタに見えている値ではありません。差だけを比べるので、FFFF_FFFF から 0 に戻るところも、ほかと同じように判定します。
- STAT-02：`ap_refreshes_apart` は `t_software_wait`（SW-04）でも失敗しました。このテストは、WAIT 0 の REFRESH をわざと 2 つ送ります。ソフトウェアのコマンドについて 5.7 節を守るのはソフトウェアだけで（5.2#5）、ブロックが守るのは自分のコマンドだけです（5.7#1）。つまり決まりを曲げているのはテストなので、例外はこのテストだけに認めます。内容は次の表にあります。
- PHY-06：CL 24 の READ のデータは、コマンドのサイクルの 6 サイクルあとに始まります。CWL 16 の WRITE では 4 サイクルあとです。この 2 つの間隔は、これまで回帰のどの実行にもありませんでした。
- カバーグループ自体も、各テストの終わりに確かめます。行ごとの「ちょうど」の回数は、別の方法で求めている `ddr_rules` と一致しなければなりません（`DISTANCES`）。開いたままのバーストや要求が残っていてもいけません（`COVERAGE_OPEN`）。最初の比較で、新しいコードの誤りが 1 つ見つかりました。開いたバンクがないときの全バンク PRECHARGE を数えていましたが、5.7#22 では 0 回と数えます。

### テストが曲げている 3 つの決まり

| テスト | 内容 | 必要な理由 | その間も見ているもの |
| --- | --- | --- | --- |
| `t_unwritten_line` | `axi4_if` のアサーションを止め、モニタの `AXI4_UNKNOWN` を情報に下げる。RVALID が 1 で RDATA に X があるサイクルだけで、1 回の実行に 16 ビート | エージェントは RDATA の X をすべてエラーとするが、RST-04 はこの X を求めている | `ap_controls_known` が、項目の挙げる出力を毎サイクル見る。スコアボードは、各ビートの RID、RRESP、RLAST を比べる。次のサイクルには、すべての検査が戻る |
| `t_refresh_states` | DRAM の間隔は 160 サイクル。最後の部分だけ、ブロックの間隔を 70 にする | トラフィックなしで負債を 8 にするには、ブロックの間隔より長い TRFC が要る。それまでの部分は、どちらも 160 | 止めている検査はない。`ddr_rules` は、PHY インターフェースではブロックの間隔で、ピンでは DRAM の間隔で判定する。DRAM には 142 サイクルに 1 回以上 REFRESH が届く |
| `t_software_wait` | 近い REFRESH を 2 つ送る間だけ、`ap_refreshes_apart` が求める間隔を 16 サイクルから 2 サイクルにする。2 つともソフトウェアのコマンドのときに限る。テストが、`ddr_rules` の同じ例外と並べて入れたり切ったりする | SW-04 は、TRFC より近い 2 つの REFRESH を求めている | 5.2#3 と 5.2#4 の 2 サイクルは判定する。ブロック自身の REFRESH には、その間も 16 サイクルを求める |

`t_refresh_states` の以前の版は、ピンの検査に渡す間隔を全体で 3 倍にしていました。いまの版は、検査を変えていません。

### 届かないビンと cover

ビンを除外するスクリプトはありません。届かないビンは、名前に `_unreached` の付く別のカバーグループに入れました。レポートには残り、ほかのカバーグループの未到達のビンを隠すこともありません。2026-12-29 に、メンテナーがこの 50 ビンを目標から外すことを[了承しました](d6.ja.md#カバレッジの対象から外すビン)。仕様、設計、サンプリングが変わったときや、どれかのビンに届いたときは、理由を見直します。

| 項目 | ビン | 理由 | 根拠 |
| --- | --- | --- | --- |
| ACC-05 | 16 個：読み出しで、理由が PSTRB、範囲より下、範囲より上、時期の違い。アクセス種別 4 つのそれぞれ | これらの理由があるのは書き込みだけ | 4.1#11、4.1#12。スコアボードが、すべての PSLVERR をこの規則と比べている |
| ACC-05 | 6 個：RO、W1C、WO への書き込みで、範囲より下と上 | 4.3 節で範囲があるのは RW のフィールドだけ | 4.3#4 から 4.3#32。スコアボードは上と同じ |
| ACC-05 | 2 個：RO、W1C への書き込みで、時期の違い | 4.3 節で時期が決まっているのは RW と WO のフィールドだけ | 同じ |
| CMD-07 | 1 個：1 サイクルに 4 つのコマンド | 仕様書は許している（5.6#8）。設計の出力は、READ か WRITE、ACTIVATE、PRECHARGE に 1 つずつ。REFRESH とソフトウェアのコマンドは単独で出る | [mc_sched.sv](../../rtl/mc_sched.sv) のポートと、プロパティ `ap_refresh` |
| CMD-07 | 6 個：フェーズ 1 から 3 の MRS と ZQCL | ソフトウェアのコマンドはフェーズ 0 に出る | 5.2#3。すべてのテストで `ddr_rules` の `SW_PHASE` |
| LIM-09 | 16 個のうち 15 個：PRECHARGE から MRS、ZQCL。余り 0 でフェーズ 0 からの 1 個を除く | どちらもソフトウェアのコマンドで、フェーズ 0 に出る。ブロック自身の PRECHARGE のあとは、TRP を待ってからソフトウェアに制御が渡る | 5.2#3 と 5.1#8。`SW_PHASE` と `HANDOVER` |
| REF-09 | 4 個：負債 0 で間隔が終わるとき。トラフィックの 4 種類それぞれ | 5.8#2 は、期限の来たエッジで負債を返すことを許している。設計は、負債が 0 でないときだけ始める | [mc_refresh.sv](../../rtl/mc_refresh.sv) の形式検証のプロパティ `ap_due` |

ほかに 2 つの項目が、起こりえない場合を求めていました。STAT-02 の文は、その後メンテナーが改めました。いまは、READ、WRITE、ACTIVATE のそれぞれが連続する 2 サイクルに出ることと、DRAM の動作中に 2 つの REFRESH がちょうど 16 サイクル離れることを求めています。

| 項目 | 場合 | 理由 | 代わりに示すもの |
| --- | --- | --- | --- |
| STAT-02 | 連続するサイクルの REFRESH | DRAM の動作中は、TRFC が 64 以上なので 16 サイクル以上離れる（4.3#23、5.7#21）。ソフトウェアは、リセット中の DRAM や SW-04 のテストで、もっと速く送ってもよい（5.2#5）。それでも、次のコマンドが出るのは 2 サイクル以上あとになる（5.2#3、5.2#4） | `ap_refreshes_apart` は両方の間隔を求め、すべてのテストで成り立つ。`cp_count_refreshes` は、ちょうど 16 サイクル離れた 2 つの REFRESH で成立する。DRAM の動作中に最も近い場合で、そこでも `ap_count_near` がカウンタを判定する。連続した場合も数えることは、[mc_stats.sv](../../rtl/mc_stats.sv) のプロパティ `ap_refresh` が示す。このプロパティは、間隔について何も仮定していない |
| LIM-04 | MRS、ZQCL の前の TRP が、ピンでちょうどになる | デバイスの TRP は 11 か 17 で、ソフトウェアのコマンドの間隔は 4 の倍数 | [D4](d4-rules.ja.md#テスト) の `ddr_rules_limits`。D5 の LIM-05 と同じ |

## t_turn_over_enable の修正

D5 のこのテスト（LIM-02）は、CWL を 20 にするために、立ち上げのあとで MR2 を書いていました。Q-23 の回答では、テストは手順 6 より後にモードレジスタを書きません。そこで、最初からこの CWL で DRAM を立ち上げるようにしました。手順はこれまでどおり C ドライバが実行し、MR2 への MRS と、TIM0 から TIM3、LAT の値だけを `ddr_mc_mode_sw` がテストの値に替えます。残りの部分と目標は変えていません。

| 項目 | 修正前 | 修正後 |
| --- | --- | --- |
| シード 1 から 5 | 実行し直していない | すべて合格。1 回 7 から 9 秒 |
| 有効化をまたぐ最小の間隔 | WRITE から READ が 60 クロック（制限 39）、READ から WRITE が 63 クロック（制限 31）（[D5](d5-bench.ja.md)） | どのシードでも同じ |
| `top_twtr_short` | 見つかる。見つけるのは RTL のアサーション `ap_sums` だけ | 同じ |
| `limits_lost_at_rest` | 見つからない | 見つからない。これまでどおり `t_faw_over_enable` が見つける |

2 つのバグは、修正前と修正後のテストに対して、どちらもシード 1 で流しました。

## 実行したもの

Apple シリコンの Mac で、ほかのセッションと同時に実行しました。時間は、カバレッジを取ったときのプロセッサ時間です。

### D5 のテストで埋まらないもの

次の節の回帰から、D5 の項目表の 107 実行だけのビンを集めました。ビルドは 1 つです。ほかのセッションのテストと統合する前の結果です。合計は、セッションのスクリプトが名前で足したものです。

| 項目 | 未到達 | 内訳 |
| --- | --- | --- |
| PHY-06 | 42 のうち 17 | CL の余り 0 と 2、CWL の余り 2 と 3 |
| LIM-08 | 186 のうち 13 | 2400 で、ACTIVATE から REFRESH の 1 つ上、PRECHARGE から REFRESH の 2 か 3 上、REFRESH からの両方。両方の速度で、PRECHARGE から MRS、ZQCL のすべての間隔 |
| LIM-09 | 298 のうち 16 | ACTIVATE から PRECHARGE と、REFRESH から次のコマンドの余り 2、別グループへの WRITE から READ の余り 1、単独のビン 3 つ、PRECHARGE から MRS、ZQCL |
| REF-09 | 31 のうち 3 | 負債 7 の読み出しと書き込み、負債 8 の読み出し |

covergroup のほかの 7 項目は、届かないビンを除いてすべて埋まりました。1 回か 2 回の実行でしか届いていないビンもあります。

### 統合の前

2026-12-29 に、20 項目の行を写しの項目表に足し、機能テストを 1 つのビルドで流しました。123 実行のうち 122 が合格です。`t_software` は、`ap_refreshes_apart` の最初の版のために失敗しました（「選んだこと」を参照）。項目の行が挙げるカバーグループは、すべてのビンが埋まりました。`evidence.py` の 19 行は、18 行が合格です。STAT-02 の行は、同じ理由で失敗しました。そのあとで、このアサーションと cover、`t_refresh_states` の最後の部分を直しました。

テストは、シード 1 から 5 で合格しました。1 回の時間は、フェーズの 2 つのテストが 28 から 48 秒、`t_refresh_states` が 15 から 22 秒、ほかは 11 秒以下です。

### 統合の後

2027-01-02 に、修正を入れて `main` の `6fb8604` の上で流しました。マシンが混んでいたので、時間は前の約 2 倍です。

| テスト | シード | 結果 | 1 回のプロセッサ時間 |
| --- | --- | --- | --- |
| `t_limit_phases` | 1 から 3 | 合格 | 62 から 69 秒 |
| `t_limit_phases_2400` | 1 から 3 | 合格 | 64 から 67 秒 |
| `t_refresh_states` | 1 から 3 | 合格 | 36 から 37 秒 |
| `t_software` | 1 から 3 | 合格 | 21 から 22 秒 |
| `t_latencies` | 1 から 3 | 合格 | 18 秒 |
| `t_reset_outputs` | 1 から 3 | 合格 | 16 から 18 秒 |
| `t_turn_over_enable` | 1 から 3 | 合格 | 17 から 18 秒 |
| `t_pin_limits_2400` | 1 から 3 | 合格 | 9 から 13 秒 |
| `t_pin_limits` | 1 から 3 | 合格 | 8 から 10 秒 |
| `t_long_idle` | 1 から 3 | 合格 | 10 から 11 秒 |
| `t_unwritten_line` | 1 から 3 | 合格 | 8 秒 |

`t_refresh_states` では、ちょうど 16 サイクル離れた REFRESH の組が、どの実行でも 34 組ありました。PHY-06、LIM-08、LIM-09 は、これらのテストのシード 1 と 2 だけで、すべてのビンが埋まります。

### レジスタのテストと合わせて

[レジスタ](d6-registers.ja.md)のテストとこのアサーションを初めて一緒に流したのは、`295b5c8` の回帰です。テストの 169 ジョブのうち 166、`evidence.py` の 19 行のうち 18 が合格しました。失敗したのは `t_count_wrap`、`t_software_wait`、`t_software_close` と STAT-02 の行で、理由は「選んだこと」に挙げた 2 つです。修正のあと、2027-01-02 に次のテストを流しました。

| テスト | シード | 結果 |
| --- | --- | --- |
| `t_count_wrap`、`t_software_wait`、`t_software`、`t_counters`、`t_count_and_clear`、`t_refresh_states` | 1 から 3 | 合格 |
| `t_access_cycle`、`t_set_and_clear`、`t_reserved_bits`、`t_refused_settings`、`t_no_action`、`t_log_kept`、`t_log_same_cycle`、`t_idle_and_enable`、`t_late_address`、`t_end_of_work`、`t_slow_manager`、`t_reset_during`、`t_full_start_1600`、`t_full_start_2400`、`t_full_queue` | 2 | 合格 |
| 立ち上げを 2 回足した `t_latencies` | 1 から 3 | 合格。17 から 23 秒 |

アサーションだけを動かして、次の 2 つも確かめました。

- `ap_count_near`：カウンタを FFFF_FFFE、7FFF_FFFE、8000_0000、0、1234_5678 のどれかに書き換え、そのあとの 4 つのコマンドのうち 1 つを数えないか、2 回数えます。40 通りのどれでも、エラーが 1 つ出ます。カウンタが値を受け取らない場合と、書き換えを規則に伝えない場合も、エラーになります。正しいカウンタは、コマンドの 3 サイクルあとまでなら合格し、4 サイクルから失敗します。
- `ap_refreshes_apart`：REFRESH を 2 つ送ります。例外を入れると、ソフトウェアのコマンドは間隔 1 サイクルで失敗し、2 と 15 で合格します。ブロックのコマンドは 2 と 15 で失敗し、16 で合格します。例外がなければ、15 で失敗します。

`t_latencies` に足した立ち上げで、回帰のどの実行でも動かなかった [mc_dfi.sv](../../rtl/mc_dfi.sv) の 3 つのトグルに届きました。数はシード 1 での立ち上がりの回数で、立ち下がりも同じです。

| 信号 | 4 回の立ち上げ | 6 回の立ち上げ |
| --- | --- | --- |
| `wr_new[3]` | 0 | 94 |
| `rd_new[5]` | 0 | 53 |
| `rd_valid_q[5]` | 0 | 53 |

## 埋め込んだバグ

どのバグも、項目のシミュレーションをすべてのシードで流しました（`scripts/mutate.py`）。項目表は、この記録のテストを足した写しです。22 個すべてが見つかり、期待したメッセージが実行の報告の中にありました。`sched_column_not_last`、`sched_refresh_last_phase`、`top_postpone_six` は設計の誤りではありません。仕様の範囲内の動作で、目標に届かないテストがエラーで終わることを示すためのものです。

| バグ | 内容 | 項目とテスト | 期待したメッセージ |
| --- | --- | --- | --- |
| `dfi_command_after_reset` | 同じエッジでリセットが来ても、コマンドが PHY インターフェースに出る | RST-03、`t_reset_outputs` | `ap_reset_outputs` |
| `axi_rvalid_from_data` | RVALID が読み出しデータに左右され、データが不定なら RVALID も不定になる | RST-04、`t_unwritten_line` | `ap_controls_known` |
| `top_refresh_at_rest` | 無効で仕事のない間も、間隔ごとに REFRESH が出る | EN-07、`t_long_idle` | `ap_quiet` |
| `phy_activate_early` | PHY のモデルのバグ。ACTIVATE が 1 スロット早く出る | LIM-04、`t_pin_limits` | `pins/TRP` |
| `cov_groups_swapped` | カバレッジが、同じバンクグループの ACTIVATE の組と、別グループの組を取り違える | LIM-04、`t_pin_limits` | `DISTANCES` |
| `cov_refused_waits` | カバレッジが、拒否された読み出しのラインを要求として数える | BAD-01、`t_shapes` と `t_refused` | `COVERAGE_OPEN` |
| `sched_refresh_last_phase` | REFRESH がいつもフェーズ 3 に出る | LIM-09、`t_limit_phases` | `GOAL_OPEN` |
| `sched_column_not_last` | READ と WRITE がフェーズ 3 に出ない | PHY-06、`t_latencies` | `GOAL_OPEN` |
| `top_postpone_six` | POSTPONE の 7 が 6 として働く | REF-09、`t_refresh_states` | `GOAL_OPEN` |
| `sched_column_when_urgent` | リフレッシュが緊急の間も READ と WRITE が続く | REF-09、`t_refresh_states` | `ap_urgent_first` |
| `limits_trfc_short` | REFRESH のあとの待ちが 8 クロック短い | REF-09、`t_refresh_states` | `ap_refreshes_apart` |
| `top_busy_lingers` | STATUS.BUSY が 5 サイクル長く残る | STAT-01、`t_counters` | `ap_busy_falls` |
| `top_busy_without_writes` | 応答済みの書き込みが DRAM に届く前に STATUS.BUSY が落ちる | STAT-01、`t_counters` | `ap_busy_with_work` |
| `top_reads_counted_late` | STAT_RD が READ を 5 サイクル遅れて数える | STAT-01、`t_counters` | `ap_count_near` |
| `axi_ninth_read`、`axi_ninth_write` | 9 本目のバーストを受け付ける | AXI-05、`t_axi_rules` | `ap_eight_reads`、`ap_eight_writes` |
| `sched_row_in_vain` | 要求の READ や WRITE の前に、その行を閉じてしまう | CMD-01、`t_banks` | `ap_no_row_in_vain` |
| `stats_wrap_lost` | STAT_REF が、最大値のところで REFRESH を 1 つ数え落とす | STAT-03、`t_count_wrap` | `ap_count_near` |
| `stats_wrap_twice` | STAT_RD が、0 に戻るときの READ を 2 回数える | STAT-03、`t_count_wrap` | `ap_count_near` |
| `init_refresh_twice` | WAIT 0 のソフトウェアの REFRESH が、連続する 2 サイクルに出る | SW-04、`t_software_wait` | `ap_refreshes_apart` |
| `dfi_far_read_early` | コマンドの 6 サイクルあとに始まる READ のデータを、1 サイクル早く取り込む | PHY-06、`t_latencies` | `SCB_DATA` |
| `dfi_far_write_early` | コマンドの 4 サイクルあとに始まる WRITE のデータを、1 サイクル早く出す | PHY-06、`t_latencies` | `SCB_DATA` |

- EN-06、AXI-09、CMD-03、REF-04、STAT-02 の行は `evidence.py` だけで、判定には回帰全体が要ります。そのため、これらのアサーションのバグには、シミュレーションで見つけられる別の項目を書きました。`evidence.py` の行は正しい設計でも失敗するので、`scripts/mutate.py` はこれを飛ばすようにしました。
- 初めの 17 個は、統合後の RTL とベンチで流し直しました。最後の 5 個は、回帰のあとの修正と一緒に加えたものです。このとき `limits_trfc_short` と `top_reads_counted_late` も流し直し、同じメッセージで見つかっています。
- ほかに 1 つ試し、取りやめたバグがあります。制限が最後に終わる先行コマンドではなく、最後に出た先行コマンドと比べるものです。`t_limit_phases` では見つかりませんでした。制限は仕事のないときにしか変わらず、2 つは必ず同じコマンドになるためです。代わりに `cov_groups_swapped` を入れました。
- カバーグループのビンごとのバグはありません。LIM-08 と LIM-09 の行は `DISTANCES` が、EN-09、ORD-07、CMD-07、REF-09 のもとになる要求は `COVERAGE_OPEN` が確かめます。

## 確認していないこと

| 項目 | 確かめ方 |
| --- | --- |
| カバーグループ、アサーション、テスト、この記録は、まだ誰もレビューしていない | 別のセッションか人が[チェックリスト](../ai/REVIEW.ja.md)で見る |
| `295b5c8` のあとの修正を入れた回帰全体。とくに `e_stat_02` | `python3 scripts/dv.py regress --tag functional --evidence` |
| CL 24 と CWL 16、CL 22 と CWL 18 の組を、デバイスが 1 つの速度で許すか。値そのものは 4.3 節が許している。テストの制限は DDR4-1600 のもので、5.3 節ではその CL は 11、CWL は 9。コードは DRAM のモデルと同じ。モデルの[レビュー](d4-model.ja.md#未確認)は文書 [2] の公開された写しと比べたが、このセッションは [2] を読んでいない | 文書 [1] の速度の表と、[2] のモードレジスタの節 |
| LIM-04 のうち、ピンで起こりえない場合を未到達のままにしてよいか。決定の記録がまだない | 上のビンと同じく、メンテナーが決める |
| シード 1 から 5 以外と、Linux での実行 | 夜間の回帰と CI |
| この記録のために形式検証は流していない。表に挙げた `ap_due` と `ap_refresh` は、D2 で合格したもの | `python3 tools/local_ci.py --only formal` |
| ほかの段階とセッションの埋め込んだバグは、`tb/env/` を変えたあとに流していない。`t_turn_over_enable` の 2 つだけは流した | `python3 tools/local_ci.py --only mutants` |
| 連続するサイクルの REFRESH をカウンタが正しく数えることは、シミュレーションではなくプロパティが示している | `dv.py formal` の対象 `mc_stats` |
