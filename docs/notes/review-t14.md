# T-14 review of the ports and clock of ddr_mc

[日本語](review-t14.ja.md) · The English version is the reference.

2026-12-29 · Codex · Independent review of `fb069dc4dfacc9671095b564ea7313d22c05be5c` on `main`

## Result

| Item | Requirement | Finding |
| --- | --- | --- |
| PORT-01 | RQ-PORT-01, RQ-PORT-02 | All 54 ports match by name, direction and width. There are 28 inputs (358 bits) and 26 outputs (359 bits). No missing, duplicate or extra port. |
| CLK-01 | RQ-CLK-01 | Every flip-flop uses the rising edge of `clk`. I found no use of `clk` as data, no other clock and no latch. |

The [item table](../../vplan/ddr_mc_items.sheets.toml) defines the two checks. Under C-12 in the [plan](../../vplan/ddr_mc_plan.toml), repeat the relevant check for any RTL file that changes after this review. The Git tree for `rtl/` is `bb95d00843c9a5020aa0b06410505680e90cf66e` on both `de4df7e` and `fb069dc`. The SHA-256 of the [Word specification](../dut/ddr_mc_spec.docx) at the reviewed commit matches the digest in [spec.txt](../../vplan/spec.txt).

## PORT-01

I compared rows 2–55 in section 2.1 with lines 13–66 of [ddr_mc.sv](../../rtl/ddr_mc.sv). The table below gives the common value on each pair of lines. `I` means input and `O` means output. Scalars have width 1. All vectors run from width minus one down to zero. The script also compared the entire elaborated port list by name, independently of declaration order. This catches extra ports anywhere in the list, including the APB PPROT and AXI4 lock, cache, protection, QoS, region and user ports excluded by 2.1#56.

The only top-level parameter is `QDEPTH` (lines 10–12 and 69, section 8). It changes the scheduler and queue internally. All top-level widths are literals or scalars. The default of 8 and each integer from 4 through 16 gave the same interface.

| Specification | RTL line | Port | I/O | Bits |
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

Section 3#1 requires one clock and state changes only on its rising edge. I read all 14 SystemVerilog files under `rtl/`, including [the generated register module](../../rtl/regs/ddr_mc_regs.sv). The other two files there, `regs/ddr_mc_regs.toml` and `regs/ddr_mc_regs.h`, are the register description and the C header. They contain no HDL processes.

The two process columns and the last column give source line numbers. The property column counts statements.

| File | `always_ff` | `always_comb` | Properties | Child `.clk` connections |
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

- All 56 sequential blocks have exactly `@(posedge clk)`. The 184 concurrent properties (102 assertions, 49 assumptions and 33 covers) sample the same edge. After removing comments, these event controls, 14 input declarations and 14 direct child connections account for every occurrence of `clk`. No reset is in an event list.
- The eight banks in `ddr_mc`, the two FIFOs and eight copies of `g_turn` in `mc_axi` bring the sequential block count to 102 per design. Each of the 21 child instances including `u_sched.u_queue` receives its parent's `clk` directly. The count includes property support, for example both blocks in `mc_map` and line 430 of the register module. The latter has the APB state at line 272. The 17 declaration initializers of `started_q`, `from_reset_q` and `pick_q` set constant starting values for checks. Their subsequent updates use the same edge.
- I checked all 19 combinational blocks for paths that retain an old value. The register decoder assigns every select, initializes `refused` and clears all of `rdata` before filling fields. Both combinational blocks in `mc_dfi` set defaults before writing slices. The AXI, queue, limits and scheduler blocks give each result a starting value before conditional updates, including inside generated loops. In the FIFO, line 36 reads memory continuously and line 39 writes on the rising edge. A conditional write there holds data between writes without inferring a latch.

## Tool results and limits

The primary checks used Python 3.12.14 and Verilator 5.054 on the original files. Both lint with `-Werror-LATCH` and elaboration with assertions enabled exited 0 in all 14 runs. In each elaborated tree all 347 references to `clk` were either the 21 child connections or the 326 positive-edge sensitivity entries. The tree includes processes introduced for properties and stores a reused module definition once. The last output column counts `always_ff` blocks by instance, including each copy of a reused module.

I also used Yosys 0.70+post (`0c11ea098`) to check for inferred storage. Its Verilog reader stopped at the property in `ddr_mc.sv` line 175 and, after omitting the properties, at the cast in `mc_dfi.sv` line 180. Only for this supplementary check I built a temporary input without those 184 property statements and put parentheses around the four-bit cast under `~`. All procedural blocks remained. For each depth `check -assert` reported 0 problems. I traced 523 D flip-flop cells and 55 memory write ports to the rising edge of their module’s `clk`. The 15 memory read ports are combinational. There was no latch. These are intermediate cells before optimization. One cell can hold multiple bits.

Yosys reported array expansion and a resize from 39 to 37 bits at the internal FIFO `u_cut.wdata` in [mc_axi.sv](../../rtl/mc_axi.sv) lines 149–150. The concatenation has 3 + 26 + 8 bits. Verilator reported 37 bits at both ends on the original RTL. In the Yosys output the connection has 37 bits and bits 36–8 still carry `rb_new` and `araddr[29:4]` in order. This warning affects neither the external port list nor the clock connections.

I did not establish data-path equivalence of the temporary input, inspect a mapped implementation or check the external PHY clock. To investigate the warning further, compare the complete FIFO input against the original expression with a second SystemVerilog synthesis front end. For a physical implementation trace the clock pins and latches again in its netlist and measure the PHY clock ratio at the pins. T-14 covers the controller RTL. I found no question about the specification.

## Reproduction

Run this in a shell from the repository root with Python assertions enabled. It extracts the two scripts from this record, reads the pinned revision and keeps all output under `work/`. Only the supplementary check creates an adjusted HDL input.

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

### Original files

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

The two tables above contain the row output. The remaining output gives the totals followed by the depth, ports, child connections, sensitivity entries, clock references and sequential blocks by instance.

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

### Supplementary cell check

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

The output counts cells by instance. The per-depth Yosys logs are `cells-4.log` through `cells-16.log`.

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
