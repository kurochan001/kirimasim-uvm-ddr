# kirimasim-uvm-ddr が認めているオープンソースツールと用途

[English](OPEN_SOURCE_TOOLS.md) · [README](../README.ja.md) · [AI 開発方針](../AI_POLICY.ja.md)

DDR と AXI の要求に基づき、独立したスコアボードでコントローラを照合します。DUT とテストベンチのどちらに原因があるか判断する前に、タイミングの仮定、シード、最初に失敗した検査を記録します。

表では最低要件（≥）、固定版、動作確認例を区別します。ツールは記載した用途に限って使います。

| ツール | 認められている用途 | 利用条件と制限 | 根拠 |
| --- | --- | --- | --- |
| kirimasim、Accellera UVM | DDR4 コントローラと DRAM・PHY モデルを動かします。 | 固定版との一致を `dv.py doctor` で調べます。手引きの kirimasim 0.7.1 と UVM 2020.3.2 は動作確認例です。 | [手引き](manual/USER_MANUAL.ja.md) |
| kirimasim-regress、openpyxl | 検証計画を検査し、各試行を報告します。 | 計画の版、テスト名、シードを対応付けます。ブックの検査だけでは DUT の合否を判定できません。 | [手引き](manual/USER_MANUAL.ja.md) · [requirements.txt](../requirements.txt) |
| kirimasim-formal、kirimasim-formal-native、kirimasim-unr | 選択したブロックを検査し、カバレッジの未達箇所を調べます。 | 仮定と深さを記録し、入力列を再生し、必要な証明書を検査します。 | [formal.yml](../.github/workflows/formal.yml) |
| Verilator 5.054 | RTL の幅の警告を調べます。 | 2027-01-02 に、保守者がこの用途に限って認めました。lint だけに使い、シミュレーションはしません。CI では使わず、ほかの警告は判断に使いません。 | [D6 の記録](notes/d6.ja.md#幅の警告) |
| Python ≥ 3.12、unittest | ローカル検査を実行し、試験環境を確認します。 | 完了した検査とスキップした検査の内訳を報告します。 | [local_ci.py](../tools/local_ci.py) |

## 一覧にない用途とソースコードの扱い

一覧にないツールや用途は、名前、版、目的、根拠にしたい情報を添えて事前に[保守者に確認](https://github.com/kurochan001/kirimasim-uvm-ddr/issues/new/choose)してください。CI で使用した実績だけで、出力を期待値の根拠にはできません。

ツールの実行許可はソースの閲覧や移植の許可を含みません。実装担当には GPL・LGPL のソースを渡しません。[商用 EDA ツールの制限と承認手順](../AI_POLICY.ja.md)に従ってください。
