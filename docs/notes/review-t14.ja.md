# T-14 ddr_mc のポートとクロックのレビュー

[English](review-t14.md) · 英語版が正本です。

2026-12-29 · Codex · `main` の `fb069dc4dfacc9671095b564ea7313d22c05be5c` を RTL の作者とは別のセッションで確認しました。

## 結果

| 項目 | 要求 | 確認結果 |
| --- | --- | --- |
| PORT-01 | RQ-PORT-01、RQ-PORT-02 | 54 本すべてで名前、方向、幅が一致しました。入力 28 本（358 ビット）、出力 26 本（359 ビット）です。欠落、重複、余分なポートはありません。 |
| CLK-01 | RQ-CLK-01 | すべてのフリップフロップが `clk` の立ち上がりを使います。`clk` をデータとして使う論理、別のクロック、ラッチは見つかりませんでした。 |

[検証項目表](../../vplan/ddr_mc_items.sheets.toml)の 2 項目を確認しました。[計画](../../vplan/ddr_mc_plan.toml)の C-12 に従い、今後 RTL に変更があれば、変わったファイルについて該当する確認を繰り返します。`rtl/` の Git ツリーは `de4df7e` と `fb069dc` で同じ `bb95d00843c9a5020aa0b06410505680e90cf66e` です。対象コミットの[仕様書の正本](../dut/ddr_mc_spec.docx)の SHA-256 は [spec.txt](../../vplan/spec.txt) に記載された値と一致しました。

## PORT-01

2.1 節の 2～55 番と [ddr_mc.sv](../../rtl/ddr_mc.sv) の 13～66 行を 1 本ずつ照合しました。次の表の名前、方向、幅は双方に共通です。`I` は入力、`O` は出力です。スカラーは幅 1 で、ベクターの添字はすべて幅から 1 を引いた値から 0 までの降順です。さらに、展開後の全ポートを宣言順によらず名前で照合しました。2.1#56 で除外した APB の PPROT と AXI4 のロック、キャッシュ、保護、QoS、リージョン、ユーザー信号を含め、どこに余分なポートがあっても検出できます。

最上位のパラメーターは `QDEPTH` だけです（10～12、69 行、仕様書 8 節）。内部のスケジューラとキューに影響します。最上位のポートはすべてスカラーか幅を定数で直接指定したベクターです。既定値 8 の場合と 4～16 の各整数を指定した場合で、外部のポートはすべて同一でした。

| 仕様書 | RTL 行 | ポート | 入出力 | ビット数 |
| --- | ---: | --- | --- | ---: |
| 2.1#2 | 13 | `clk` | I | 1 |
| 2.1#3 | 14 | `rst_n` | I | 1 |
| 2.1#4 | 15 | `paddr` | I | 12 |
| 2.1#5 | 16 | `psel` | I | 1 |
| 2.1#6 | 17 | `penable` | I | 1 |
| 2.1#7 | 18 | `pwrite` | I | 1 |
| 2.1#8 | 19 | `pwdata` | I | 32 |
| 2.1#9 | 20 | `pstrb` | I | 4 |
| 2.1#10 | 21 | `pready` | O | 1 |
| 2.1#11 | 22 | `prdata` | O | 32 |
| 2.1#12 | 23 | `pslverr` | O | 1 |
| 2.1#13 | 24 | `s_axi_arid` | I | 4 |
| 2.1#14 | 25 | `s_axi_araddr` | I | 32 |
| 2.1#15 | 26 | `s_axi_arlen` | I | 8 |
| 2.1#16 | 27 | `s_axi_arsize` | I | 3 |
| 2.1#17 | 28 | `s_axi_arburst` | I | 2 |
| 2.1#18 | 29 | `s_axi_arvalid` | I | 1 |
| 2.1#19 | 30 | `s_axi_arready` | O | 1 |
| 2.1#20 | 31 | `s_axi_rid` | O | 4 |
| 2.1#21 | 32 | `s_axi_rdata` | O | 64 |
| 2.1#22 | 33 | `s_axi_rresp` | O | 2 |
| 2.1#23 | 34 | `s_axi_rlast` | O | 1 |
| 2.1#24 | 35 | `s_axi_rvalid` | O | 1 |
| 2.1#25 | 36 | `s_axi_rready` | I | 1 |
| 2.1#26 | 37 | `s_axi_awid` | I | 4 |
| 2.1#27 | 38 | `s_axi_awaddr` | I | 32 |
| 2.1#28 | 39 | `s_axi_awlen` | I | 8 |
| 2.1#29 | 40 | `s_axi_awsize` | I | 3 |
| 2.1#30 | 41 | `s_axi_awburst` | I | 2 |
| 2.1#31 | 42 | `s_axi_awvalid` | I | 1 |
| 2.1#32 | 43 | `s_axi_awready` | O | 1 |
| 2.1#33 | 44 | `s_axi_wdata` | I | 64 |
| 2.1#34 | 45 | `s_axi_wstrb` | I | 8 |
| 2.1#35 | 46 | `s_axi_wlast` | I | 1 |
| 2.1#36 | 47 | `s_axi_wvalid` | I | 1 |
| 2.1#37 | 48 | `s_axi_wready` | O | 1 |
| 2.1#38 | 49 | `s_axi_bid` | O | 4 |
| 2.1#39 | 50 | `s_axi_bresp` | O | 2 |
| 2.1#40 | 51 | `s_axi_bvalid` | O | 1 |
| 2.1#41 | 52 | `s_axi_bready` | I | 1 |
| 2.1#42 | 53 | `phy_reset_n` | O | 1 |
| 2.1#43 | 54 | `phy_cke` | O | 1 |
| 2.1#44 | 55 | `phy_cs_n` | O | 4 |
| 2.1#45 | 56 | `phy_act_n` | O | 4 |
| 2.1#46 | 57 | `phy_bg` | O | 4 |
| 2.1#47 | 58 | `phy_ba` | O | 8 |
| 2.1#48 | 59 | `phy_a` | O | 68 |
| 2.1#49 | 60 | `phy_wrdata_en` | O | 4 |
| 2.1#50 | 61 | `phy_wrdata` | O | 128 |
| 2.1#51 | 62 | `phy_wrdata_mask` | O | 16 |
| 2.1#52 | 63 | `phy_rddata_en` | O | 4 |
| 2.1#53 | 64 | `phy_rddata` | I | 128 |
| 2.1#54 | 65 | `phy_rddata_valid` | I | 1 |
| 2.1#55 | 66 | `irq` | O | 1 |

## CLK-01

3#1 ではクロックを 1 本とし、状態が変化するのはその立ち上がりだけと定めています。[生成したレジスター](../../rtl/regs/ddr_mc_regs.sv)を含む `rtl/` の SystemVerilog ファイル全 14 本を読みました。ほかの 2 本はレジスターの定義 `regs/ddr_mc_regs.toml` と C のヘッダー `regs/ddr_mc_regs.h` で、HDL のプロセスはありません。

`always_ff`、`always_comb`、子への接続の各列はソースの行番号です。プロパティの列は文の数です。

| ファイル | `always_ff` | `always_comb` | プロパティ数 | 子への `.clk` 接続 |
| --- | --- | --- | ---: | --- |
| rtl/common/sync_fifo.sv | 39, 41, 61, 85 | - | 8 | - |
| rtl/ddr_mc.sv | 225 | - | 1 | 97, 129, 143, 163, 187, 193, 199, 207, 212, 237, 244 |
| rtl/mc_axi.sv | 98, 155, 185, 211, 307, 316, 399, 425 | 143, 196 | 10 | 150, 182 |
| rtl/mc_bank.sv | 60, 93, 107, 160, 161 | - | 25 | - |
| rtl/mc_dfi.sv | 99, 133, 186 | 62, 167 | 5 | - |
| rtl/mc_errlog.sv | 46, 75, 89, 110, 111 | - | 9 | - |
| rtl/mc_init.sv | 33 | - | 1 | - |
| rtl/mc_limits.sv | 81, 144, 172, 270, 271 | 184 | 24 | - |
| rtl/mc_map.sv | 33, 60 | - | 8 | - |
| rtl/mc_queue.sv | 60, 110, 112, 131, 155, 178, 179 | 54, 100, 142, 159, 170 | 15 | - |
| rtl/mc_refresh.sv | 45, 72, 86, 124, 125 | - | 21 | - |
| rtl/mc_sched.sv | 210, 227, 254, 256, 272, 336, 337 | 114, 132, 154, 179, 303, 319 | 27 | 79 |
| rtl/mc_stats.sv | 21 | - | 9 | - |
| rtl/regs/ddr_mc_regs.sv | 272, 430 | 149, 201, 222 | 21 | - |

- 順序回路の 56 ブロックはすべて `@(posedge clk)` だけで動きます。並行プロパティ 184 件（アサーション 102、仮定 49、カバー 33）も同じエッジで値を採ります。コメントを除くと、これらのイベント制御、入力宣言 14 か所、子への直接接続 14 か所で、すべての `clk` を説明できます。リセットをイベントに含めた箇所はありません。
- `ddr_mc` の 8 バンクと `mc_axi` の FIFO 2 個、`g_turn` 8 個を展開すると、順序回路は設計全体で 102 ブロックです。`u_sched.u_queue` を含め、子インスタンス 21 個すべてに親の `clk` が直接届きます。件数にはプロパティ用の回路も含みます。例えば `mc_map` の 2 か所とレジスターモジュールの 430 行です。APB のレジスター本体は 272 行にあります。`started_q`、`from_reset_q`、`pick_q` の宣言時の初期化 17 か所は検査用に初期値を定数で与え、その後は同じ立ち上がりで更新します。
- 組み合わせ回路 19 か所すべてで、以前の値が残る経路がないかを調べました。レジスターのデコーダーは選択信号をすべて代入し、`refused` に初めの値を与え、`rdata` 全体をゼロにしてからフィールドを埋めます。`mc_dfi` の組み合わせ回路 2 か所も部分代入の前に既定値を与えます。AXI、キュー、制限、スケジューラの各回路は、生成ループの中も含め、条件付きの更新に先立って各結果に値を与えます。FIFO のメモリは 36 行で連続的に読み、39 行で立ち上がりに書きます。条件が成り立たない間は書き込まずに値を保ち、ラッチは生じません。

## ツールでの確認と限界

原文を Python 3.12.14 と Verilator 5.054 で調べました。`-Werror-LATCH` を付けた lint とアサーションを有効にした展開は、どちらも 14 回すべて終了コード 0 でした。展開後の構文木では、各回とも `clk` の参照 347 件が、子への接続 21 件と立ち上がりのイベント 326 件に分かれました。構文木にはプロパティから生成されたプロセスも含まれ、再利用するモジュールの定義は一度だけ現れます。出力の最終列では、再利用した分も含めてインスタンスごとに `always_ff` を数えました。

補助検査には Yosys 0.70+post（`0c11ea098`）を使いました。Verilog の読み込みが `ddr_mc.sv` の 175 行のプロパティで止まり、プロパティを除くと `mc_dfi.sv` の 180 行のキャストで止まりました。補助検査専用に、プロパティの文 184 件を除き、`~` の内側の 4 ビットへのキャストを括弧で囲んだ一時入力を作りました。手続きブロックはすべて残しました。各深さで `check -assert` の報告は問題 0 件でした。セルの接続をたどると、D フリップフロップ 523 セルとメモリ書き込み 55 ポートはすべて各モジュールの `clk` の立ち上がりで動き、メモリ読み出し 15 ポートは組み合わせ回路でした。ラッチはありませんでした。最適化前の中間セルの数で、1 セルが複数ビットを持つ場合があります。

Yosys は配列の展開と、[mc_axi.sv](../../rtl/mc_axi.sv) の 149～150 行にある内部 FIFO の `u_cut.wdata` を 39 ビットから 37 ビットに調整するという警告を出しました。連結式は 3 + 26 + 8 ビットです。原文を展開した Verilator では接続の両端が 37 ビットでした。Yosys の出力でも接続は 37 ビットで、上位の 36～8 ビットには順に `rb_new` と `araddr[29:4]` がつながっています。この警告は外部ポートとクロックの接続には影響しません。

今回の範囲はコントローラーの RTL です。一時入力のデータ経路が原文と等価か、実装後の回路と外部 PHY のクロックがどうなるかは未確認です。警告をさらに調べるには、別の SystemVerilog 合成ツールで FIFO 入力全体を原文の式と照合します。実装時にはネットリストでクロック端子とラッチを再確認し、端子で PHY のクロック比を測ります。仕様の解釈を保守者に尋ねる点はありませんでした。

## 再現手順

リポジトリ直下で Python のアサーションを有効にして実行します。英語版から以下と同じスクリプト 2 本を取り出し、対象コミットを読み、すべての出力を `work/` 内に置きます。加工した HDL 入力を作るのは補助検査だけです。

```sh
(
set -eu
mkdir -p work
d=$(mktemp -d work/t14.XXXXXX)
git archive fb069dc4dfacc9671095b564ea7313d22c05be5c rtl vplan/spec.txt | tar -xf - -C "$d"
awk -v d="$d" '
  /^```python$/ {out=d "/" (++n==1 ? "audit.py" : "cells.py"); next}
  /^```$/ {out=""; next}
  out!="" {print >out}
' docs/notes/review-t14.md
cd "$d"
mkdir tmp
export TMPDIR="$PWD/tmp"
python3 audit.py
python3 cells.py
)
```

### 原文の確認

```python
# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
import json, re, subprocess
from collections import Counter
from pathlib import Path

files = sorted(Path("rtl").rglob("*.sv"))
spec = Path("vplan/spec.txt").read_text().split("2.1 Ports\n")[1].split("\n2.2 APB4")[0]
rows = [s.split("(row) ")[1].split(" | ", 4) for s in spec.splitlines() if "(row)" in s]
want = {p: (d.upper(), int(w)) for p, d, w, c, _ in rows}
assert len(rows) == len(want) == 54
assert all(c == ("-" if p == "clk" else "clk") for p, d, w, c, _ in rows)
lines = Path("rtl/ddr_mc.sv").read_text().splitlines()
for i, (p, d, w, _, _) in enumerate(rows, 2):
    declaration = lines[i + 10].strip().rstrip(",")
    size = "" if w == "1" else f"[{int(w)-1}:0] "
    assert " ".join(declaration.split()) == f"{d.lower()} logic {size}{p}"
    print(f"| 2.1#{i} | {i+11} | {chr(96)}{p}{chr(96)} | {d[0]} | {w} |")
for d in ("INPUT", "OUTPUT"):
    widths = [w for side, w in want.values() if side == d]
    print(d, len(widths), "bits", sum(widths))

total = Counter()
for f in files:
    src = re.sub(r"//[^\n]*", "", f.read_text())
    assert "/*" not in src and chr(96) not in src
    rest, ff = re.subn(r"\balways_ff\s+@\(posedge clk\)", "", src)
    rest, prop = re.subn(r"\b(?:assert|cover|assume) property \(@\(posedge clk\)", "", rest)
    rest, decl = re.subn(r"\binput\s+logic\s+clk\s*,", "", rest)
    rest, pin = re.subn(r"\.clk\s*,", "", rest)
    assert decl == 1 and not re.search(r"@|\b(clk|posedge|negedge|always|always_ff|always_latch|initial)\b", rest), f
    def at(token):
        return ", ".join(str(i) for i, s in enumerate(src.splitlines(), 1) if token in s) or "-"
    print("|", f, "|", at("always_ff"), "|", at("always_comb"), "|", prop, "|", at(".clk,"), "|")
    total.update(ff=ff, comb=src.count("always_comb"), prop=prop, decl=decl, pin=pin)
print("files", len(files), dict(total))

def nodes(x):
    if isinstance(x, dict):
        if "type" in x:
            yield x
        for y in x.values():
            yield from nodes(y)
    if isinstance(x, list):
        for y in x:
            yield from nodes(y)

for q in [None, *range(4, 17)]:
    args = ["verilator", "--top-module", "ddr_mc", "--assert", "--Mdir", "ast"]
    if q is not None:
        args.append(f"-GQDEPTH={q}")
    for opts in (["--lint-only", "-Werror-LATCH"], ["--json-only"]):
        subprocess.run(args + opts + files, check=True, stdout=subprocess.DEVNULL)
    tree = json.loads(Path("ast/Vddr_mc.tree.json").read_text())
    ns = {n["addr"]: n for n in nodes(tree)}
    def width(n):
        t = ns[n["dtypep"]]
        assert t["type"] == "BASICDTYPE"
        hi, lo = map(int, t.get("range", "0:0").split(":"))
        assert lo == 0
        return hi + 1
    top, = [m for m in tree["modulesp"] if m["name"] == "ddr_mc"]
    param, = [n for n in top["stmtsp"] if n.get("isGParam")]
    assert param["name"] == "QDEPTH" and int(param["valuep"][0]["name"].split("h")[1], 16) == (q or 8)
    def blocks(m):
        return sum(n.get("keyword") == "always_ff" for n in nodes(m)) + sum(
            blocks(ns[n["modp"]]) for n in nodes(m) if n["type"] == "CELL")
    ports = [n for n in top["stmtsp"] if n.get("varType") == "PORT"]
    got = {n["name"]: (n["direction"], width(n)) for n in ports}
    assert len(ports) == len(got) and got == want, got.items() ^ want.items()
    cells = [n for n in ns.values() if n["type"] == "CELL"]
    edges = [n for n in ns.values() if n["type"] == "SENITEM"]
    used = []
    for cell in cells:
        pin, = [n for n in cell["pinsp"] if n["name"] == "clk"]
        ref, = pin["exprp"]
        used.append(ref["addr"])
        if cell["name"] == "u_cut":
            wd, = [n for n in cell["pinsp"] if n["name"] == "wdata"]
            assert width(wd["exprp"][0]) == width(ns[wd["modVarp"]]) == 37
    for edge in edges:
        assert edge["edgeType"] == "POS"
        ref, = edge["sensp"]
        used.append(ref["addr"])
    refs = [n["addr"] for n in ns.values() if n["type"] == "VARREF" and n["name"] == "clk"]
    assert Counter(used) == Counter(refs)
    print(q or "default", len(got), len(cells), len(edges), len(refs), blocks(top))
```

行ごとの出力は上の 2 つの表に載せました。残りの出力は集計と、左から深さ、ポート数、子への接続数、イベント数、クロック参照数、インスタンスごとに数えた順序回路のブロック数です。

```text
INPUT 28 bits 358
OUTPUT 26 bits 359
files 14 {'ff': 56, 'comb': 19, 'prop': 184, 'decl': 14, 'pin': 14}
default 54 21 326 347 102
4 54 21 326 347 102
5 54 21 326 347 102
6 54 21 326 347 102
7 54 21 326 347 102
8 54 21 326 347 102
9 54 21 326 347 102
10 54 21 326 347 102
11 54 21 326 347 102
12 54 21 326 347 102
13 54 21 326 347 102
14 54 21 326 347 102
15 54 21 326 347 102
16 54 21 326 347 102
```

### セルの補助検査

```python
# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
import json, re, subprocess
from collections import Counter
from pathlib import Path

src = "\n".join(f.read_text() for f in sorted(Path("rtl").rglob("*.sv")))
src, n = re.subn(r"(?m)^ *\w+: (?:assert|assume|cover) property \([^;]*\);", "", src)
src, k = re.subn(r"~(4'\(fetch_strb [^;]+\));", r"~(\1);", src)
assert (n, k) == (184, 1)
Path("body-check.sv").write_text(src)
ops = "add and eq ge gt le logic_and logic_not logic_or lt mul mux ne neg not or pmux pos reduce_or shift shiftx shl shr sub xor"
def visit(name):
    m = modules[name]
    bit, = m["ports"]["clk"]["bits"]
    count = Counter()
    for cell in m["cells"].values():
        t, pins, p = cell["type"], cell["connections"], cell["parameters"]
        uses = [key for key, bits in pins.items() if bit in bits]
        if t in modules:
            assert uses == ["clk"] and pins["clk"] == [bit]
            count.update(visit(t))
        elif t in ("$dff", "$memwr_v2"):
            assert uses == ["CLK"] and pins["CLK"] == [bit] and int(p["CLK_POLARITY"], 2) == 1
            assert t == "$dff" or int(p["CLK_ENABLE"], 2) == 1
            count[t] += 1
        elif t == "$memrd":
            assert not uses and int(p["CLK_ENABLE"], 2) == 0
            count[t] += 1
        else:
            assert not uses and t in ["$" + op for op in ops.split()], t
    return count

for q in range(4, 17):
    cmd = f"read_verilog -sv body-check.sv; hierarchy -check -top ddr_mc -chparam QDEPTH {q}; "
    cmd += "proc -noopt; check -assert; write_json cells.json"
    log = subprocess.check_output(["yosys", "-Q", "-T", "-p", cmd], text=True, stderr=subprocess.STDOUT)
    Path(f"cells-{q}.log").write_text(log)
    modules = json.loads(Path("cells.json").read_text())["modules"]
    axi, = [m for m in modules.values() if "u_cut" in m["cells"]]
    w = axi["cells"]["u_cut"]["connections"]["wdata"]
    assert len(w) == 37 and w[8:] == axi["ports"]["araddr"]["bits"][4:30] + axi["netnames"]["rb_new"]["bits"]
    print(q, dict(sorted(visit("ddr_mc").items())))
```

セル数はインスタンスごとに集計しています。深さごとの Yosys のログは `cells-4.log` から `cells-16.log` です。

```text
4 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
5 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
6 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
7 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
8 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
9 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
10 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
11 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
12 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
13 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
14 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
15 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
16 {'$dff': 523, '$memrd': 15, '$memwr_v2': 55}
```
