# 段階 D6 の記録：トラフィック、性能、リフレッシュ

[English](d6-traffic.md) · 英語版が正です。違いがあるときは英語版に従います。

確認した環境：kirimasim 0.7.5、UVM 2020.3.2。

[計画のブック](../../vplan/ddr_mc_plan.xlsx)のタスク T-20 と T-22 の記録です。対象は優先度 2 と 3 の 23 項目で、バースト、順序、PHY へのデータ、特殊な制限値、リフレッシュ、ランダムなトラフィック、性能を扱います。加えて、ORD-02 のテストを強くし、CMD-04 に 2 つ目のテストを作りました。1 つのセッションが、[D5 のベンチ](d5-bench.ja.md)の上にテストを書きました。このセッションは RTL、モデル、検査を読みましたが、どれも変更していません。

23 項目のすべてにテストがあり、すべて合格します。ブロック、モデル、検査の不具合は見つかりませんでした。

## テスト

目標が 1 つでも起きなければ、テストはエラーで終わります。目標は、項目の「網羅すること」の列です。どのテストも、スコアボード、2 つの `ddr_rules`、アサーションが判定します。多くのテストは、ポートから自分で数えた値とも比べます。

| テスト | 項目 | 内容 |
| --- | --- | --- |
| `t_read_after_write` | ORD-02 | 変更した。一部の回では、書き込みのあとの読み出しが待つ間、ブロックが読み出しを続けて処理する |
| `t_ids` | AXI-04 | 同じ ID のバーストの順序。前半は 2 つの ID を使い、後半は、続く 8 つのバーストの ID がすべて違う |
| `t_data_first` | AXI-06 | 書き込みデータがアドレスより 0、1、10、100 サイクル早く来る。前のバーストのデータの途中にもアドレスが来る |
| `t_early_response` | AXI-07 | 応答は、最後のビートより後、WRITE より前に来る。急ぎのリフレッシュがすべての WRITE を止めている間も同じ |
| `t_eight_open` | AXI-08 | 読み出しと書き込みを 12 ずつ同時に出し、マネージャは初め応答を受け取らない。どちらも 8 つまで受け付けられる |
| `t_no_answers_taken` | AXI-10 | マネージャが、リフレッシュの 10 周期の間、読み出しデータを受け取らない。次は応答を、最後は両方を受け取らない。リフレッシュは続く |
| `t_long_waits` | AXI-11 | マネージャの各 VALID が待つ長さを数える。ランダムなトラフィック、逆方向の長い連続、多数の短い読み出しの 3 通り |
| `t_refused_between` | BAD-02 | 4 つに 1 つのバーストが拒否され、ID は 3 つだけ。同じ ID の拒否されたバーストと処理されるバーストが、互いを待つ |
| `t_write_after_read` | ORD-03 | 読み出しの最後のビートのハンドシェイクから決めた距離で、同じラインに書く。読み出しは古いデータを返す |
| `t_same_line_writes` | ORD-04 | 同じ 2 ラインへの 8 つのバースト。ID はすべて違い、ストローブに穴がある |
| `t_same_lines` | ORD-05 | 8 ラインへの 2,000 のバースト。そのあと、2 ラインに書き、逆の順に読む |
| `t_open_rows` | CMD-02 | バンクを 1,000 サイクルより長く開いておく。仕事がない間と、ほかのバンクに仕事がある間。そのあと同じ行を使う |
| `t_in_order` | CMD-05 | MAX_PASS を 0 にしたランダムなトラフィック |
| `t_most_passes` | CMD-04 | 6 つか 7 つの書き込みが待ち、開いた行の読み出しが、そのそれぞれをちょうど MAX_PASS 回追い越す。MAX_PASS は 255 と、128 から 254 の値 |
| `t_write_bytes` | PHY-02 | 16 バイトがすべて違うラインを、ランダムな場所に書く。ブロックを通さず、DRAM のモデルの中を読む |
| `t_phy_delays` | PHY-04 | 同じバーストを、PHY の遅延を変えて繰り返す。ラインごとに遅延が変わる場合もある |
| `t_stalled_buffer` | PHY-05 | 読み出しを隙間なく続け、最初の READ から 1 から 40 サイクルの各距離で RREADY を 0 にする |
| `t_any_limits` | LIM-06 | 制限値の 20 通りの設定で、200 バーストずつ。無効化から次の有効化までの間に、TRFC と TFAW を変える |
| `t_refresh_alone` | REF-05、REF-03 | `mc_refresh` だけのビルド `refresh_alone`。リフレッシュが負債から引かれるサイクルを、テストが選ぶ |
| `t_postpone_all` | REF-03 | リクエストが待ち続ける状態を、POSTPONE のすべての値で作る |
| `t_lost_refreshes` | REF-06 | TREFI 64、TRFC 1023 で 40 周期。リフレッシュが失われ、負債が 9 の間に REF_LATE をクリアする |
| `t_random_device` | RND-01 | 5.3 節の DRAM で、1,000 のランダムなバースト |
| `t_random_sizes` | RND-01 | メモリの 3 つのサイズを 1 回の実行で通す。それぞれ、短くした tREFI を使う |
| `t_sequential_reads`、`t_sequential_writes` | PERF-02 | アドレス 0 からの 16 ビートの読み出し 64 個と、同じ形の書き込み |
| `t_random_reads` | PERF-04 | メモリ全体のランダムな場所から、1 ラインずつ 256 回の読み出し |
| `t_longest_latency` | PERF-05 | POSTPONE 0 で読み出しを続ける。周期が終わるたびに、受け付けたばかりの読み出しがリフレッシュを待つ |

`env.waits` は、`t_long_waits` だけでなく、ベンチのすべてのテストでマネージャの待ちを数えます。限界は 4,000 サイクルです。

## 選んだこと

| 選んだこと | 理由 |
| --- | --- |
| `ddr_mc_follow` は、バースト、リクエスト、行、リフレッシュを、ポートだけから数える。判定はしない | テストの目標にはブロックの状態が要る。スコアボード自身の働きを示す目標を、スコアボードから取らないため |
| `t_lost_refreshes` は、周期の終わりが REFRESH のサイクルかその 3 サイクル前までにあるとき、REFRESH のあとの REF_LATE が 0 でも認める | 5.8#2 により、周期の終わりと同じエッジでリフレッシュが引かれると、負債は 9 のまま変わらない。改めて 9 になるわけではないので、5.8#9 は何も立てない。このエッジはポートに現れない。それ以外の回では、REF_LATE が 0 ならエラー。負債が 9 になる回は 1 回の実行に 7 つあり、0 を認めるのは 2 つ、認めないのは 5 つ |
| `t_any_limits` は、STATUS.BUSY が 0 になったらすぐに TRFC を変え、すぐにブロックを有効にする | LIM-06 についての決定のとおり。5.1#8 により、ブロックは古い TRFC が終わるまで BUSY なので、まだ続いている可能性があるのは、大きくした TRFC だけ。有効化がその中に入ることを、テストが求める |
| `t_random_device` は、4 つに 1 つのバーストに、計画した長さ、開始位置、方向を与える。8 つに 1 つを、計画した理由で拒否させる。残りはすべてランダム | すべてをランダムに選ぶと、シードによっては現れない形が出る |
| `t_random_device` の POSTPONE は、シードが 0 から 7 の中で決める。リフレッシュの期限が来ている間の無効化は、負債が 1 以上なら認める | 大きな負債とトラフィックの種類の組み合わせは、EN-09 と REF-09 が受け持つ |
| `t_most_passes` では、読み出しが書き込みを追い越す。待つのは、最初の読み出しより前に応答が来た書き込み | 5.5 節により、これらの読み出しは書き込みの後ろに並ぶので、追い越しは 5.6#7 の回数に入る。1 つの方向だけでは、これほど多くは追い越せない。ブロックには方向ごとに 16 ライン分の場所しかなく、待っているラインは場所を空けないため |
| 7.2 節の限界は、どのテストにも書いていない | 測った値と項目表を、実行ツール kirimasim-regress が比べる（[性能の限界](#性能の限界)） |

## 実行したもの

実行はすべて macOS（Apple シリコン）で、同時に 6 つまでです。「合わせたツリー」は、`657b525` の上に作ったこのセッションのブランチです。[カバレッジのセッション](d6-coverage.ja.md)のカバーグループとアサーションを含みます。RTL は `6fb8604` と同じです。

| 実行したもの | 結果 |
| --- | --- |
| `t_lost_refreshes`、`t_postpone_all`、`t_refresh_alone`、`t_any_limits`、`t_phy_delays`、`t_write_bytes`、`t_stalled_buffer`、`t_random_device`、`t_random_sizes` を、`6fb8604` の RTL でシード 1 から 5 | 45 回すべて合格 |
| 表のほかのテストを、`fe77539` の RTL でシード 1 から 5。`t_random_reads` と `t_longest_latency` はシード 1 から 10 | すべて合格 |
| 最終形の `t_random_device` と `t_random_sizes` を、合わせたツリーで、カバレッジありでシード 1 から 5 | 10 回すべて合格 |
| `t_most_passes` を、合わせたツリーで、カバレッジありでシード 1 から 5 | 5 回すべて合格 |
| 表のほかの 24 個のテストを、合わせたツリーで、カバレッジありでシード 1 と 2 | 48 回すべて合格 |
| ベンチのほかの 74 個のテストを、合わせたツリーでシード 1 | 72 個が合格。`t_software_wait` と `t_count_wrap` は失敗する。この 2 つは `295b5c8` でも失敗する（[下の節](#テストで分かったこと)） |
| `ddr_scoreboard`（スコアボードの自己テスト） | 合格 |
| スクリプトの単体テスト（合わせたツリー） | 401 個。1 つが失敗する。項目表にまだテストのない項目のパッチが 15 個あるため（[未確認](#未確認)）。ほかはすべて合格 |

シード 1 から 5 での、1 回の実行のプロセッサ時間（秒）：

| テスト | 最短 | 最長 |
| --- | --- | --- |
| `t_read_after_write` | 15 | 16 |
| `t_ids` | 6 | 11 |
| `t_data_first` | 5 | 9 |
| `t_early_response` | 6 | 9 |
| `t_eight_open` | 3 | 7 |
| `t_no_answers_taken` | 21 | 33 |
| `t_long_waits` | 7 | 21 |
| `t_refused_between` | 15 | 23 |
| `t_write_after_read` | 5 | 9 |
| `t_same_line_writes` | 7 | 8 |
| `t_same_lines` | 21 | 24 |
| `t_open_rows` | 17 | 18 |
| `t_in_order` | 10 | 28 |
| `t_sequential_reads`、`t_sequential_writes` | 3 | 6 |
| `t_random_reads` | 5 | 6 |
| `t_longest_latency` | 11 | 19 |

次の表のテストは、ほかのプログラムでマシンが混んでいる間に測りました。18 コアに対して、負荷は 70 から 165 でした。前にも測ったテストは、そのときの 2 倍から 3 倍かかっています。そのため、上限の目安です。`t_random_device` の 1,000 バーストは、RND-01 が決めています。

| テスト | 最短 | 最長 |
| --- | --- | --- |
| `t_write_bytes` | 7.0 | 7.7 |
| `t_phy_delays` | 43.4 | 52.3 |
| `t_stalled_buffer` | 24.3 | 26.1 |
| `t_any_limits` | 78.0 | 83.2 |
| `t_refresh_alone` | 2.4 | 3.4 |
| `t_postpone_all` | 43.3 | 45.7 |
| `t_lost_refreshes` | 10.5 | 11.2 |
| `t_most_passes` | 16.8 | 17.6 |
| `t_random_device` | 73.4 | 90.1 |
| `t_random_sizes` | 74.0 | 92.6 |

## ランダムなテストが届く範囲

[カバレッジのセッション](d6-coverage.ja.md)のカバーグループを、`t_random_device` と `t_random_sizes` のシード 1 から 5 でまとめた結果です。この 2 つのテストで、設計の 901 行のうち 888 行、568 の分岐のうち 555 に届きます。

| カバーグループ | 当たったビン |
| --- | --- |
| AXI-12、BAD-03、CMD-07、EN-09 と、REF-09 のバンク | すべて |
| MAP-03 のバンク | 86 のうち 82 |
| MAP-03 のアドレスのビット | 427 のうち 424 |
| ORD-07 | 33 のうち 27 |
| REF-09 | 24 のうち 19 |
| LIM-08 | 186 のうち 161 |
| PHY-06 | 42 のうち 25 |
| LIM-09 | 298 のうち 132 |
| ACC-05 | 36 のうち 16 |

- 2 つのテストの最初の形は、一部のバンクに届きませんでした。使うアドレスの範囲が、いつもグループのバンク 0 から始まっていたからです。`t_random` のシード 1 から 5 を加えても、86 のうち 73 でした。今は、テストの各部分が 1 つずつ先のバンクから始まります。
- このセッションの目標は、残ったビンを求めません。カバレッジのセッションの記録によると、MAP-03、ORD-07、ACC-05 は、届くビンを D5 のテストがすべて埋めます。PHY-06、LIM-08、LIM-09、REF-09 には、そのセッションの専用テストがあります。

[mc_queue.sv](../../rtl/mc_queue.sv) の追い越しのカウンタは、8 つの場所のそれぞれに 8 ビットあります。`t_most_passes` がないと、このセッションのテストでは追い越しは 63 回までで、`t_passes` の連続は 40 バーストです。`t_most_passes` があると、場所 0 から 6 のすべてのビットが両方向に変わります。場所には、5.5 節の順にリクエストが並びます。場所 7 の後ろには、追い越せるリクエストがないので（5.6#7）、その 8 ビットは 0 のままです。

## 性能の限界

テストは、測った値を `measurements.json` に書きます。kirimasim-regress がそれを限界と比べるのは、項目表の行の「測定値」の列に規則があるときだけです。`6fb8604` では、PERF-01 と PERF-03 も含めて、規則のある行がありませんでした。つまり、この 2 つの限界はどのツールも判定していませんでした。5 項目の規則は、このセッションが提案する行に入れてあります。

表の写しにこの規則を入れると、判定は次のとおりでした。遅い 3 つの設計は、写しの中で手で作ったものです。`mutants/` にパッチはありません。これらの設計ではテスト自体は合格し、不合格になりうるのは限界だけだからです。

| 項目 | 測定値 | 限界 | 設計 | 最も古いリクエストを追い越さない | 制限値を長くした | 列コマンドを遅くした |
| --- | --- | --- | --- | --- | --- | --- |
| PERF-01 | `read_latency` | 20 | 14 | 14 | 14 | 14 |
| PERF-02 | `sequential_reads` | 1120 | 1037 | 1037 | 1039 | 1931、不合格 |
| PERF-02 | `sequential_writes` | 1120 | 1027 | 1027 | 1027 | 1896、不合格 |
| PERF-03 | `both_directions` | 1280 | 957 | 957 | 1453、不合格 | 2826、不合格 |
| PERF-04 | `random_reads`、シード 1 から 5 | 900 | 701 から 732 | 773 から 843 | 1020 から 1024、不合格 | 実行していない |
| PERF-05 | `longest_latency`、シード 1 から 3 | 250 | 108 から 118 | 112 から 123 | 267 から 280、不合格 | 実行していない |

- 「制限値を長くした」設計では、ブロック `mc_limits` に TRRD 15、TFAW 63、TCCD_L 15 と、600 クロック長い TRFC を与えます。「列コマンドを遅くした」設計では、READ と READ、WRITE と WRITE の間を必ず 15 クロック空けます。どちらもすべての規則を守るので、不合格の理由は値だけです。例外が 1 つあります。列コマンドを遅くした設計では、`t_sequential_reads` が次のリフレッシュまで続き、テスト自体が `PERF_CONDITIONS` でそれを報告します。
- PERF-02 は、列コマンドを遅くした設計には反応しますが、長くした制限値には反応しません。1,024 ビートにはポートが 1,024 サイクルを使い、DRAM はその半分の時間でラインを渡せるからです。
- 最も古いリクエストをどのリクエストも追い越さないスケジューラでも、7.2 節の限界はすべて守られます。つまり、これらの限界では、並べ替えが失われたことは分かりません。これは D5 の `t_passes` が見つけます。この設計では、`PASSES` と 2 つの未達の目標で終わります。

## 埋め込んだバグ

`scripts/mutate.py` は、下の各バグをシード 1 で検出しました。表に「手動」とあるものは別です。「シード」の列は、バグを入れた写しで、手動で試したシードです。試したシードのすべてで見つかりました。

| パッチ | 項目 | 見つけたテスト | シード | ID |
| --- | --- | --- | --- | --- |
| `queue_read_overtakes` | ORD-02 | `t_read_after_write`、`t_same_lines` | 1 から 5、1 と 2 | SCB_ORDER、READ_AFTER_WRITE、CROSSED |
| `axi_same_id_order` | AXI-04 | `t_ids` | 1 から 3 | SCB_DATA |
| `axi_wready_early` | AXI-06 | `t_data_first` | 1 から 3 | SCB_READY |
| `axi_response_waits` | AXI-07 | `t_early_response` | 1 から 3 | GOAL_OPEN |
| `axi_ninth_burst` | AXI-08 | `t_eight_open` | 1 から 3 | NINTH_BURST、SCB_READY |
| `refresh_waits_for_answers` | AXI-10 | `t_no_answers_taken` | 1 から 3 | SCB_REFRESH_TIME、ACCOUNT |
| `axi_reads_wait` | AXI-11 | `t_long_waits` | 1 から 5 | WAIT_LONG |
| `axi_turn_lost` | AXI-11 | `t_long_waits` | 1 から 5 | SCB_DEADLINE |
| `axi_refused_first` | BAD-02 | `t_refused_between` | 2、3 | SCB_RESP、SCB_DATA |
| `axi_read_from_buffer` | ORD-03 | `t_write_after_read` | 1 から 5 | SCB_DATA、WRITE_AFTER_READ |
| `axi_low_strobes_kept` | ORD-04 | `t_same_line_writes` | 1 から 3 | SCB_WRDATA、MIRROR |
| `sched_closes_unused` | CMD-02 | `t_open_rows` | 1、2 | SCB_REASON |
| `sched_one_pass_more` | CMD-05 | `t_in_order` | 1 から 3 | SCB_PASS、OUT_OF_ORDER |
| `axi_bytes_swapped` | PHY-02 | `t_write_bytes` | 1 から 3 | COLUMN、SCB_WRDATA |
| `axi_few_lines_sent` | PHY-04 | `t_phy_delays` | 1、2 | AXI4_MGR_STUCK |
| `axi_read_without_room` | PHY-05 | `t_stalled_buffer` | 1 から 3 | SCB_DATA |
| `top_twtr_short` | LIM-06 | `t_any_limits`、手動 | 1 から 5 | 2 つの検査の TWTR_L |
| `refresh_urgent_late` | REF-03 | `t_postpone_all`、`t_refresh_alone` | 1 から 3、1 | DEBT、NOT_STOPPED、DEADLINE、SCB_URGENT、URGENT_CMD |
| `refresh_edge_lost` | REF-05 | `t_refresh_alone` | 1 から 3 | REFRESH_ACCOUNT、REFRESH_URGENT、REFRESH_WANTED、REFRESH_LATE |
| `refresh_late_again` | REF-06 | `t_lost_refreshes` | 1 から 3 | REF_LATE、SCB_REGISTER |
| `axi_line_129_lost` | RND-01 | `t_random_device`、`t_random_sizes` | 1 から 3 | AXI4_MGR_STUCK |
| `queue_passes_seven_bits` | CMD-04 | `t_most_passes` | 1 から 3 | SCB_PASS、PASSED_TOO_OFTEN、`ap_max_pass` |
| `queue_passes_move_short` | CMD-04 | `t_most_passes` | 1 から 3 | SCB_PASS、PASSED_TOO_OFTEN、`ap_sound` |

- `axi_wready_early`、`axi_turn_lost`、`sched_one_pass_more`、`top_twtr_short`、`refresh_edge_lost` は以前からのパッチです。先頭には別の検査の名前があり、そのままにしています。
- `t_any_limits` は `limits_window_hidden` を見つけません。このテストは、63 クロックの枠がまだ開いている間に、1 回の実行で 16 回 TFAW を短くします。しかし、無効化と有効化をはさむと、次の ACTIVATE は、4 つ前の ACTIVATE から 76 クロック以上あとになり、枠は終わっていました。このパッチが名前を挙げているシミュレーション `mc_waits` が見つけます。
- 2 つのパッチ `queue_passes_*` は、追い越しが 127 回を超えて初めて現れます。`queue_passes_seven_bits` では、`t_passes` はシード 1 と 2 で合格してしまいます。`queue_passes_move_short` を見つけるのは、2 つのバンクを使う回だけです。
- 待っている読み出しを、同じラインへの書き込みが追い越しても、5.5#7 と 5.5#8 の規則には反しません。RTL がそうすることはありません。そのため、ORD-03 にはこの種のパッチがありません。

## テストで分かったこと

- ブロック、モデル、検査の不具合はありません。
- レジスタのセッションのテスト 2 つが、カバレッジのセッションのアサーションと同じツリーに入ってから失敗します。このセッションのテストがなくても同じです。`t_software_wait` は 2 つの REFRESH をわざと TRFC より近くに送り、`ap_refreshes_apart` がそれを報告します。`t_count_wrap` はカウンタを FFFF_FFFE にし、`ap_count_near` がその飛びを報告します。どちらのテストも、項目が求めるとおりに動いています。このセッションは、どちらも変更していません。その後、カバレッジのセッションが 2 つのアサーションを直しました（[記録](d6-coverage.ja.md)）。
- 7.2 節の限界を、どのツールも比べていませんでした（[上の節](#性能の限界)）。
- LIM-06 は、TRFC を小さくしたあとも、新しい TRFC の中で有効にするよう求めていました。5.1#8 により、これは起こりえません。この行はメンテナが決定し、テストはその内容のとおりに動きます。TRFC を 64 から 1023 にしたとき、最後の REFRESH から有効化までは 76 クロック、最初の ACTIVATE までは 92 クロックでした。1023 から 64 のときは、1,036 クロックと 1,052 クロックです。

## 未確認

| 内容 | 確かめ方 |
| --- | --- |
| 新しいテストの Linux での動作 | 項目表に名前が入ったあとの CI |
| 各パッチの項目にテストがあることを求める単体テスト。AXI-04、AXI-07、AXI-08、AXI-10、AXI-11、BAD-02、CMD-02、ORD-03、ORD-04、PHY-02、PHY-04、PHY-05、REF-03、REF-06、RND-01 の 15 個のパッチで失敗する | 行を入れたあとの `python3 -m unittest discover -s tests` |
| 2 つ目の表のテストの、ほかの負荷がないときのプロセッサ時間。2 つのランダムなテストは 60 秒程度に収めたかったが、今回はそれを超えた | 空いているマシンでの実行 |
| まれにしか失敗しない目標。5 つのシードでは分からない | 新しいシードでの夜間リグレッション |
| `t_any_limits` での各制限値の最初と最後の有効な値。テストは書き込むが、目標はレジスタで読み取っていない | ログで、TIM0 から TIM3 と LAT への書き込みを見る |
