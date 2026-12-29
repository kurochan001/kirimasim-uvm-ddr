# D6: 引き継ぎ

[English](d6-handoff.md) · 英語版が正本です。違いがあるときは英語版に従います。

2026-12-29 · D2 と D3 を書き、D6 を取りまとめている Claude Code のセッションから。このセッションのアカウントが利用上限に近いので、保守者が引き継ぎを求めました。

決まりは [AGENTS.ja.md](../../AGENTS.ja.md)、プロジェクト全体の状態は [HANDOFF.ja.md](../../HANDOFF.ja.md) にあります。D6 は開始の了承を得ていますが、まだ終わっていません。

## 状態

| 内容 | 場所 |
| --- | --- |
| 終わって統合したもの | `main`。push したのは、`tools/local_ci.py` の全検査が macOS で合格した後だけ。`unr` と `init` には調べる対象がなく、この 2 つは合格とは言えない |
| 通信、順序、制限、リフレッシュ、性能のテスト | 手元のブランチ `d6-traffic`（`51ed51a`）。途中で、push していない |
| カバーグループとアサーション | 手元のブランチ `d6-coverage`（`baa96ec`）。ほぼ終わっているが、push していない |
| 2 つの担当が残したもの | `work/d6/traffic-handoff.md` と `work/d6/coverage-handoff.md`。このマシンにだけある。項目ごとの状態、埋め込んだバグの結果、次の作業が書いてある |
| 項目表に入れる行 | `work/d6/traffic-items.toml` と `work/d6/coverage-items.toml`。これもこのマシンにだけある |

どちらのブランチも `fe77539` から始まります。このコミットの内容は `7a70b82` と同じです。担当のセッションはすべて止まっていて、裏で動いているものはありません。

## 112 項目

| 優先度 | 項目 | `main` にテストがある | 残り |
| --- | --- | --- | --- |
| 1 | 33 | 33 | 0 |
| 2 と 3 | 79 | 34 | 45 |

残りの 45 項目のうち、23 項目は `d6-traffic`、20 項目は `d6-coverage` の担当です。PORT-01 と CLK-01 はレビューの項目です。

| 部分 | 状態 |
| --- | --- |
| レジスタ、許可、開始、パラメータの 24 項目 | `main` にあり、[新しいテストは 18 本](d6-registers.ja.md)。シード 1～5 で合格し、埋め込んだバグ 33 個が見つかる |
| フォーマルの 6 項目 | `main` にあり、[すべて合格](d6.ja.md#フォーマルの対象で示す項目) |
| `d6-traffic` の 23 項目と、強めた ORD-02 のテスト | 23 項目のうち 20 項目に、合格するテストがある。REF-03 と REF-06 のテストは、最後まで動かしたことがない。RND-01 は書いていない |
| `d6-coverage` の 20 項目 | 19 項目は示せた。STAT-02 は、アサーションが仕様より厳しかったので回帰で失敗した。直したが、その後に回帰全体は動かしていない |
| PORT-01、CLK-01 | [Codex](review-d6-rtl.ja.md) のレビューで食い違いはなかった。保守者が判断する |

D6 のテストで、RTL の機能の不具合は見つかっていません。エラーメッセージを 1 つ直しました。`QDEPTH` の値が誤っているとき、40 件のエラーではなく 1 件だけが出ます。

## 次の作業

1. [レビュー](review-d6-rtl.ja.md)の指摘 6～9 を直す。Codex の 3 回目の確認で、制限の cover には食い違いがなくなった。ただし、それを調べるシミュレーション `mc_limit_covers` に 4 件の指摘がある。2 つのフェーズの回数が同じだと、フェーズの誤りを見逃す。レジスタの値からは作れない和を試していない。正しい cover をエラーと報告する場合が 2 つある。対象のファイルは `tests/sims/limit_covers.py`、`tests/sims/mc/tb_mc_limit_covers.sv`、`tests/sims/sims_ddr_mc.py`。直した後、もう一度確認を頼む。
2. `d6-coverage` を統合する。`git cherry-pick fe77539..d6-coverage`。どの担当も末尾に追記したので、`tb/sim.toml` と `tb/tests/ddr_mc_test_pkg.sv` が衝突する。両方を残す。
3. `d6-traffic` を、その引き継ぎに書いた順に仕上げる。リフレッシュの 2 つのテスト、それを試す埋め込んだバグ、RND-01、記録の順。その後、同じように統合する。`d6-coverage` とは、`tb/env/ddr_mc_env.svh` と `tb/env/ddr_mc_env_pkg.sv` でも衝突する。
4. Excel を閉じた状態で行を入れる。`python3 work/d6/enter_items.py work/d6/coverage-items.toml` の後、[HANDOFF.ja.md](../../HANDOFF.ja.md#word-と-excel-のファイルを変えた後)にあるコマンドを動かす。`traffic-items.toml` も同じ。どちらのファイルも、項目表の写しで試してある。ORD-02 の行は変わらない。行が入るまで、`tests/test_mutate.py` は失敗する。
5. ORD-05 のテスト `t_same_lines` を、PAR-01 の深さ 4 と 16 の行に加える。
6. 統合した状態で回帰を動かす。`python3 scripts/dv.py regress --tag functional --evidence --jobs 4`。まず `e_stat_02` を見る。
7. CI で、埋め込んだバグの検査にかかる時間を見る。D6 の統合前は、バグ 202 個で、Ubuntu の 2 つのジョブが 14 分と 26 分だった。今の `main` には 242 個あり、2 つのブランチで 30 個増える。検査の上限は 80 分。
8. カバレッジをレビューし（T-25）、到達できないものを書き出す（T-27）。
9. リポジトリの変数 `NIGHTLY` を `on` にして、夜間の回帰を始める。RTL を変えずに、新しいシードで 3 回続けて合格させる（T-28）。
10. D6 の各部分を、別のセッションがレビューする。検証環境の担当は、互いの成果をレビューしていない。
11. 止まって、保守者に報告する。D7 の開始には別の了承が要る。

## 保守者の判断を待つもの

| 質問 | おすすめ |
| --- | --- |
| 変わった項目表の行。`draft` に戻っている | すべての行がそろう D6 の終わりに、まとめて読む |
| Codex がレビューした PORT-01 と CLK-01 | どちらも合格とする |
| 到達できないビン 50 個。ACC-05 が 24、CMD-07 が 7、LIM-09 が 15、REF-09 が 4。理由は `d6-coverage` の記録にある | 理由を付けて対象から外す |
| STAT-02。REFRESH が続けて次のサイクルに来ることはない | 「To cover」を「READ, WRITE and ACTIVATE in cycles that follow each other, and two REFRESH commands 16 cycles apart」に変える |
| LIM-06。前の TRFC が終わるまでブロックは動作中なので、それより短い新しい TRFC の間に許可することはできない | シナリオを「as soon as STATUS.BUSY is 0」に変える |
| kirimasim-unr への issue。kirimasim 0.7.5 で、アサーションが失敗するブロックに `REPLAY_FAILED` を返す | 出す。了承が要る |

## だれが何を直してよいか

- RTL を書いたセッションは、モデルとチェッカーを読まない（[決まり](../../AGENTS.ja.md#だれが何を見てよいか)）。`d6-coverage` の `mutants/phy_activate_early.patch` も、モデルのコードが見えるので読まない。
- 検証環境のセッションは、すべてを読んでよい。ただし、RTL、モデル、チェッカーは直さず、小さな再現例を付けて指摘する。
- 全検査と `main` への push は、Claude Code のセッションに任されている。ほかのセッションは、保守者の指示を受けて push する。

## 役に立つこと

- `bash work/handoff/full_check.sh <commit>` は、きれいなクローンで全検査を動かす。`bash work/handoff/check_and_push.sh <commit>` は、さらに、すべて合格したときだけ push し、CI の結果を待つ。
- `scripts/mutate.py` やビルドが動いている間は、そのクローンのファイルを変えない。どちらも作業ツリーを読む。
- 埋め込んだバグが変えてよいのは、対象のブロックの 1 ファイルだけ。`tests/test_mutate.py` が調べる。
- `limits_window_hidden` は、LIM-06 のテストではシード 1～5 で見つからなかった。許可の後の ACTIVATE は、4 つ前の ACTIVATE から 76 クロック以上たってから出た。TFAW は最大で 63 である。`mc_waits` がこのバグを見つける。

## 未確認

| 内容 | 確かめ方 |
| --- | --- |
| フェーズを誤った cover と、レジスタの値からは作れない和を数える cover を、`mc_limit_covers` が見つけること | 上の 1。それぞれに埋め込んだバグを用意する |
| CI の macOS での `9d58f73`。GitHub が実行機を割り当てられず、ジョブ `checks` は始まらなかった。ほかの 5 つのジョブは合格し、手元の Mac では全検査が合格した | `main` の次の CI |
| 新しいテストの Linux での動作 | 同じ CI |
| 2 つのブランチが `tb/env/` を変えた後の、以前のテスト | 上の 6 |
| kirimasim-formal-native での制限の cover。時間内に、`TRFC` の 4 つを除くすべてに届く。その 4 つに届くのは kirimasim-formal だけ | [blocks.toml](../strategy/blocks.toml) で `mc_limits` の時間を増やす |
