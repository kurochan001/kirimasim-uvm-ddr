# kirimasim-formal-native 597689a の確認

[English](native-597689a.md) · 英語版が正本です。

2026-12-30 に macOS arm64 で、DDR の `3f59f81` に [597689a](https://github.com/kurochan001/kirimasim-formal-native/commit/597689ae274bad1de8a22639be9708ec142f6403) を適用しました。各ツールの版は [固定版の一覧](../../tools.lock.json) にあります。RTL、モデル、チェッカー、承認済みの要求に変更はありません。

## フォーマルの対象

[ブロック一覧](../strategy/blocks.toml) の全 11 対象を両方の検査器に渡すようにしました。従来 native が拒否していた `ddr_mc_regs`、`mc_queue`、`mc_sched`、`mc_sched_reset` を受理します。両方の検査器の結果を合わせた判定では 11 対象すべてが通りました。初回の実行で `mc_sched_reset` の `u_dut.ap_sound` に制限時間内に答えたのは kirimasim-formal だけで、native は未決着でした。

各対象の初回は `formal` の深さですべてのアサーションとカバーを検査します。`formal_covers` でさらに深く探索するときは、native の 2 回目に `--goals cover` を指定します。省略した一覧を初回と突き合わせ、カバーと仮定が一致することも確認します。もう一方の検査器は深い方でも両方を調べ、そこで見つけた違反も数えます。`mc_sched` の native 2 回の合計は、両方でアサーションも調べたときの 215 秒に対して、変更後のある実行では 29 秒でした。負荷が異なり、いずれも上限を示す値ではありません。

native の再生ツールは kirimasim の版を読み、0.7.5 のメッセージをそのまま扱います。[replay_sim.py](../../scripts/replay_sim.py) は保存したログに紛らわしい行がないかだけを調べます。[検査の仕組みを試す 14 件](../../tests/formal/run.py) は 0.7.4 と 0.7.5 で全件が期待どおりでした。フォーマルの対象がある 22 件の仕込み不具合は、0.7.5 ですべて反例を再現できました。

## リセットからの約束の検査

[実験用のスクリプト](../../tools/ddr_contracts.py) は `ddr_mc` の 14 ファイルをコンパイル順に連結します。プロパティは書き換えません。`--check-assumptions-below-top --goals assert` を使い、17 件の初期条件と、既定で次の外部の約束 2 件を `--keep-assumption` で残します。初期条件のうち 4 件はリセットを要求し、ほかはリセットまたは内部で整合する初期状態を許します。

- `u_axi.am_wlast` は AXI マネージャーが最後のビートを正しく知らせることを要求します。
- `u_axi.am_fill` は PHY がデータを返したときに応答待ちの読み出しがあることを要求します。

[ツールを準備](../guide/formal-tools.ja.md)した上で、出力先に新しいディレクトリ名を指定して実行します。

```sh
python3 scripts/dv.py formal --out work/targets
python3 scripts/mutate.py --formal --out work/bugs
python3 tests/formal/run.py --out work/harness
python3 tools/ddr_contracts.py --out work/contracts
python3 tools/ddr_contracts.py --out work/inputs --check-inputs --replay
```

深さ 5 では、外部の約束 2 件のもとで、検査に変えた仮定 96 件とスケジューラの約束 7 件を含む 285 件がすべて成立しました。最後のコマンドは外部の約束 2 件も検査し、終了値は 1 です。`u_axi.am_fill` と `u_axi.u_sent.am_pop` はサンプル 1、`u_axi.am_wlast` はサンプル 3 で違反を再現しました。

この実験はサインオフの対象外です。5 サンプルまでの結果から、それ以降のことは分かりません。外部の約束を残し `--depth 8`、全体で 150 秒の上限で試したある実行では、231 件が成立、54 件が未決着でした。負荷によって結果は変わります。全体設計のこの検査ではカバーは調べていません。
