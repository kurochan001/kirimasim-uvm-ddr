# kirimasim-uvm-ddr

本プロジェクトの開発に AI を利用しています。人が仕様と変更の採否を判断します。[AI 開発方針](AI_POLICY.ja.md)

[English](README.md) · 英語版が正本です。日英が食い違うときは英語版に従います。

[文書の案内](docs/README.ja.md) · [ユーザーマニュアル](docs/manual/USER_MANUAL.ja.md) · [FAQ](docs/FAQ.ja.md)

### 商用シミュレータおよびその他の商用EDAツールの取り扱い

商用製品のライセンス契約では、リバースエンジニアリング、競合製品の開発を目的とした利用、比較・評価結果の公開などが制限されている場合があります。

本プロジェクトでは、ライセンス契約への抵触を防ぎ、開発の独立性と検証の再現性を確保するため、個々の製品のライセンス条件にかかわらず、以下の行為を禁止します。

- 本プロジェクトの開発・調査・比較・検証を目的として、商用シミュレータやその他の商用EDAツールを実行すること
- これらの製品との動作・性能・実行結果の比較
- リバースエンジニアリングや内部動作の調査
- 上記の行為を第三者に依頼すること
- これらの製品の出力や診断情報を利用・投稿すること

第三者が取得した結果や、匿名化した抜粋・要約も禁止の対象です。ファイルの添付や外部リンクによる共有も禁止します。

実装や検証の根拠には、公開された規格・仕様、自作の最小再現例、解析解、独立した参照モデル、[プロジェクトが認めたオープンソースツール](docs/OPEN_SOURCE_TOOLS.ja.md)を使用してください。

## プロジェクトの概要

`ddr_mc` は、DDR4 SDRAM 1 個のための小さなメモリコントローラで、AXI4 のポートを持ちます。このリポジトリでは、オープンソースのツール（[kirimasim](https://github.com/kurochan001/kirimasim)、UVM、フォーマルのチェッカー）で検証します。検証環境は、AXI4 のポートから DRAM の端子までを含み、外の DRAM のモデルの差し込み口と、ブロックとチップトップで共通の C のドライバーを持つ予定です。リポジトリは [kirimasim-uvm-template](https://github.com/kurochan001/kirimasim-uvm-template) から作りました。

![マスター、ddr_mc、PHY、DRAM のつながり。その下に、仕様書から結果までの検証の流れ](docs/diagrams/project_at_a_glance.ja.svg)

計画の段階 D0 から D5 までが終わりました。できているのは、仕様書、RTL、DRAM と PHY のモデル、優先度 1 の項目を調べるテストを持つ UVM の検証環境です。カバレッジの目標と残りの項目は、作業中の段階 D6 で扱います。D7 以降はまだ始めていません。仕様書、検証項目表、計画のワークブックは、保守者が承認しました。作業の状況は [HANDOFF.ja.md](HANDOFF.ja.md) にあります。

## 最初に読むもの

| 知りたいこと | 文書 |
| --- | --- |
| 何を、どの段階で行うか。ツールに足りないもの | [案件の計画](docs/ddr/PLAN.ja.md) |
| コントローラの動作 | Word の[仕様書](docs/dut/ddr_mc_spec.ja.docx)、英語版の[テキスト](vplan/spec.txt)、[レジスタ](docs/dut/registers.ja.md) |
| 何を、どう検証するか | Excel の[検証項目表](vplan/ddr_mc_items.xlsx)と、[テキストの写し](vplan/ddr_mc_items.sheets.toml) |
| ブロックごとの手段、完了の基準、リスク、日程 | Excel の[計画のワークブック](vplan/ddr_mc_plan.xlsx)と、[テキストの写し](vplan/ddr_mc_plan.toml) |
| 設計の前に試したこと | [段階 D0 の試行](docs/notes/d0-trials.ja.md) |
| RTL の組み立てと、確かめたこと | [段階 D2 の記録](docs/notes/d2-rtl.ja.md) |
| 検証環境の組み立てと、回帰で確かめたこと | [段階 D5 の記録](docs/notes/d5-bench.ja.md) |
| コマンドの使い方 | [文書の地図](docs/README.ja.md)。多くはテンプレートから来たもの |

## 検査の実行

Python 3.12 以降と、[ユーザーマニュアル](docs/manual/USER_MANUAL.ja.md#導入)に記載したツールを用意し、次を実行します。

```sh
python3 tools/local_ci.py
```

要約の `none` は、その種類の検査の対象がまだないという意味、`PART` は、実行しなかったものがあるという意味です。どちらも合格ではありません。

## ここにあるもの

| 場所 | 内容 |
| --- | --- |
| `docs/ddr/`、`docs/dut/`、`vplan/` | 案件の計画、仕様書とレジスタの表、検証項目表、計画のワークブック |
| `rtl/`、`tb/formal/`、`mutants/` | コントローラ、フォーマルのチェッカー用のラッパー、埋め込んだバグ |
| `rtl/regs/`、`tb/ral/` | [レジスタの記述](rtl/regs/ddr_mc_regs.toml)と、`scripts/gen_regs.py` がそこから作るファイル |
| `rtl/common/`、`tb/agents/` | テンプレートから来た FIFO と、APB・AXI4 メモリ・割り込みのエージェント。AXI4 のポートでマスターの役をする `axi4_mgr` は、このプロジェクトのもの |
| `tb/ddr/` | DRAM と PHY のモデル、モニター、チェッカー `ddr_rules` |
| `tb/env/`、`tb/sw/`、`tb/tests/`、`tb/top/` | UVM の検証環境、C のドライバー、テスト |
| `tests/` | スクリプトのテストと、部品の小さなシミュレーション |
| `scripts/dv.py` | コマンドの入口 |
| `docs/PLAN.md`、`docs/notes/` の大部分 | テンプレートの計画と記録。スクリプトの理由を説明するもので、この案件の計画ではない |

## この案件で示さないこと

PHY と DRAM はモデルで、遅延、トレーニング、終端はありません。仕様書は、DRAM のメーカーの公開文書 2 点によります。JEDEC の規格や DFI に適合するとは主張しません。

## ライセンス

Apache License 2.0 with LLVM Exceptions（[LICENSE](LICENSE)）です。テンプレートから来たファイルの先頭には `Copyright (c) 2026 The kirimasim-uvm-template Authors`、この案件のファイルの先頭には `Copyright (c) 2026 The kirimasim-uvm-ddr Authors` とあります。
