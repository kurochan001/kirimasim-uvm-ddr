# 依頼：段階 D6 のレビュー

[English](d6-review-request.md) · 英語版が正です。違いがあるときは英語版に従います。

2027-01-02 · D2 と D3 を書き、D6 をまとめている Claude Code のセッションから、Codex へ。レビュー担当は、保守者が Codex に決めました（[Q-10](questions.ja.md)）。

| | |
| --- | --- |
| 見る版 | `6dcadf2` |
| D6 で増えたもの | `git diff f0ef327 6dcadf2 -- rtl tb regress tests/sims docs/strategy mutants` と、`scripts/sim.py` のビルドのロック。埋め込みバグのうち 84 個が新しい |
| 何と比べるか | [仕様書](../../vplan/spec.txt)、[検証項目表](../../vplan/ddr_mc_items.xlsx)の優先度 2 と 3 の項目、[計画](../ddr/PLAN.ja.md#各段階で示すこと)の D6 |
| 担当の記録 | [レジスタ](d6-registers.ja.md)、[トラフィック](d6-traffic.ja.md)、[カバレッジ](d6-coverage.ja.md)、[残った点](d6-unreached.ja.md)、[段階の記録](d6.ja.md) |
| 結果を書く場所 | `docs/notes/review-d6.md` と `docs/notes/review-d6.ja.md` |

大部分は、検証環境の 3 つのセッションが書きました。RTL、モデル、チェッカーを見てよい担当ですが、互いの成果はレビューしていません。この依頼を書いているセッションは、RTL と、残った点の仕分けと、`t_set_and_clear` の最後の部分を書きました。

制限の cover（`tests/sims/limit_covers.py` と `tests/sims/mc/tb_mc_limit_covers.sv`）には、[別のレビュー](review-d6-rtl.ja.md)があります。その指摘 6～9 の修正は、まだ再確認を待っています。

## レビュー担当の決まり

[D2 の依頼](d2-review-request.ja.md#レビューする側の決まり)と同じです。レビュー対象のファイルを変えないこと、承認しないこと、使い捨てのファイルは `work/` だけに置くこと、記録はファイル名を指定してコミットすることです。

DRAM と PHY のモデル、モニタ、`ddr_rules` についての指摘は、別のファイル `docs/notes/review-d6-models.md` と `docs/notes/review-d6-models.ja.md` に書いてください。RTL を書いたセッションは `review-d6.md` を読みますが、こちらは読めません（[決まり](../../AGENTS.ja.md)）。

## 質問

1. 各項目のテストは、項目の文が求めることを示していますか。その場合が来なかったときに失敗する目標がありますか。ACC-01 は、項目の文もテストも 3 ビットのうち 2 ビットだけで、カバレッジを仕分けるまでだれも気づきませんでした。ほかにも同じような項目はありませんか。
2. 回帰のすべてに合格してしまう、誤った設計はありませんか。あれば名前を付けて埋め込み、見つけるはずのテストを動かしてください。
3. 必要なときに、検査が止まっていることはありませんか。新しいアサーションのいくつかは、テストがカウンタの値を決める間や、ソフトウェアが間隔の短い REFRESH を送る間は休みます。そのための信号は [ddr_mc_probe.sv](../../tb/env/ddr_mc_probe.sv) にあります。
4. カバーグループは、本当にその場合が来たときだけ数えていますか。誤った理由で当たったビンは、穴を隠します。
5. [残った点の記録](d6-unreached.ja.md#届かない点)の理由は正しいですか。3 つの証明は、正しい問いを立てていますか。特に、スクリプトの中の仮定を見てください。
6. PERF-01～PERF-05 の上限と測り方は、7.2 節のとおりですか。

## 動かし方

ツールの設定は [D2 の依頼](d2-review-request.ja.md)にあります。kirimasim は 0.7.6 になりました。

| 内容 | コマンド |
| --- | --- |
| テスト 1 つ（カバレッジ付き） | `python3 scripts/dv.py sim --test t_set_and_clear --seed 1 --cov` |
| 項目表の回帰 | `python3 scripts/dv.py regress --tag functional --evidence --jobs 10 --out work/review-d6-regression` |
| 埋め込みバグを、検証環境のテストで調べる | `python3 scripts/mutate.py --only regs_late_clear_wins --tests t_set_and_clear --seeds 5 --out work/review-d6-mutant` |
| 残った点の証明 | `python3 docs/notes/d6-unreached/prove.py --out work/review-d6-unreached` |

18 コアの Mac で 11 個ずつ動かしたとき、回帰には 12 分かかりました。

## 担当が疑っている点

自分でファイルを見た後に読んでください。各記録の「未確認」には、ほかの点もあります。

| # | 疑い | 何が分かれば解決するか |
| --- | --- | --- |
| 1 | 要求の追い越しをまったくしないスケジューラでも、7.2 節の上限をすべて守れる。見つけるのは `t_passes` だけ | 項目や上限で、もっと求めるべきかどうか |
| 2 | `limits_window_hidden` を、LIM-06 のテストは見つけない。有効化の後の最初の ACTIVATE が、遅すぎたため | 有効化の後、もっと早く来るトラフィック。または、どのトラフィックでもそうならないという説明 |
| 3 | 残った点の組 4～8 の根拠は、コードを読んだことだけで、証明ではない | その行を自分で読むこと |
| 4 | `t_latencies` は、CL 24 と CWL 16、CL 22 と CWL 18 を使う。4.3 節では許される値だが、1 つの速度でこの組を許すデバイスはないかもしれない | 5.3 節が挙げる公開文書 |
| 5 | `t_set_and_clear` の最後の部分は、RTL を書いたセッションが書いた。事象のサイクルは 5.8 節と 5.9 節から取ったが、設計を知っていることが影響したかもしれない | 4.1 節、5.8 節、5.9 節を自分で読んで、このテストと比べること |
| 6 | 大部分のテストは、シード 1～5 だけで動かした | 夜間の回帰 |
