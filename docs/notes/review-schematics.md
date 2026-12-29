# Review of the four RTL schematics

[日本語](review-schematics.ja.md) · The English version is the reference.

2026-12-29 · Codex · `371760eac2c7db4726accdf3356a17681ad22064`

This record describes the RTL. The two D4 author sessions should skip it along with the [D2 figures](d2-rtl.md#schematics).

I found no missing design connection in these four diagrams at the default parameters. Both the check and its description need changes. The first two findings concern the check itself. The others concern the English and Japanese documents.

## Findings

1. [schematic.py](../../scripts/schematic.py) lines 38 and 179–186. A broken file can pass. Prepend a line containing `extra line` to the copy of the mc_map SVG. The XML reader fails at line 1, column 0. Both `--check` and the strict `generated` check return 0. Removing the licence or changing `from mc_map,` to `from mc_stats,` also escapes `--check`. The search can start anywhere and the drawing sum covers only the text after that comment. Compare the whole file to `file_of(block, graph, body)` with the body taken after exactly two header lines. Keep the separate diagnostics and add tests for all three cases.
2. [local_ci.py](../../tools/local_ci.py) lines 158–159. In the copy, removing the mc_map SVG alone makes `generated` fail. Removing the script too makes `python3 tools/local_ci.py --strict --only generated` pass. Require the script for this project, independently of whether the script itself exists. This finding concerns this one check. Other checks such as importing the script in the unit tests can still catch its absence.
3. [D2](d2-rtl.md#schematics) line 59 and [User manual](../manual/USER_MANUAL.md) line 775 promise too much. The graph and drawing sums are independent. The check does not redraw, compare RTL behaviour or cover all of the output of inspect. Suggested wording is “The check compares the filtered connection graph with the graph sum stored in each SVG and checks the SVG body against its stored sum. Changes that leave the graph unchanged can pass. Redraw after changing the renderer or its layout tools.” The trials below give examples.
4. [D2](d2-rtl.md#schematics) lines 41–57. Identify the FIFO as the standalone default of 8 bits × 4 words. [mc_axi](../../rtl/mc_axi.sv) (lines 75, 149 and 181) uses 37 × 8 for `u_cut` and 4 × 16 for `u_sent` with [SLOT_W = 4](../../rtl/ddr_mc.sv). Also explain that lines can coincide. The [mc_map SVG](../diagrams/mc_schematic_mc_map.svg) has 15 polylines on 11 distinct paths. The three one-bit selections of `line` for `bg` share one path. The two selections for each of `ba` and `col` do too. A reader needs the RTL for the bit positions and logic.
5. The [User manual](../manual/USER_MANUAL.md) line 224 still prints `19292db81765`. With the extension absent, doctor prints `4330615b9feb`. [Handoff](../../HANDOFF.md) line 95 correctly separates the drawing tools from the check. Add the setup step for a fresh clone. Run `npm ci --omit=dev --ignore-scripts` in the pinned extension directory, then `python3 scripts/schematic.py` at this project's root. The script loads the installed elkjs bundle directly. The D4 restriction covers all four filenames.

## Comparison with the RTL

I compared the drivers, inputs, feedback, widths and selects with the RTL and rendered all four SVGs with WebKit. I also removed the property sections in separate copies, including the final assumption in mc_init. I ran `kirimasim inspect --top=<block> --depth=all --format=json --schematic <source>` again on each copy. After excluding only the two isolated mc_map ports, the nodes and edges including multiplicities matched the filtered graphs. The four stripped graphs reported no omissions. I checked the SVG box names, both endpoints of each polyline, stroke widths and clock marks against the placed graphs.

| Block | Nodes and edges before filtering | Drawn | Clock marks | What the filter removes |
| --- | --- | --- | --- | --- |
| [mc_map](../../rtl/mc_map.sv) | 17 / 30 | 10 / 15 | 0 | After line 24, `kept_q`, `mode_q`, `line_q`, `place_q`, `started_q`. The filter also removes `clk` and `rst_n`, which feed only those registers in this graph |
| [mc_init](../../rtl/mc_init.sv) | 22 / 31 | 22 / 31 | 5 | No marker. The assumption adds no driver |
| [mc_stats](../../rtl/mc_stats.sv) | 18 / 30 | 18 / 30 | 5 | Nothing. The properties after line 37 add no driver |
| [sync_fifo](../../rtl/common/sync_fifo.sv) | 24 / 53 | 20 / 33 | 4 | After line 54, `watch_q`, `before_q`, `value_q`, `started_q` |

[design_ends and graph_of](../../scripts/schematic.py) lines 39 and 65–93 use the source location of each driver. The marker starts with `// Properties ` and at least ten hyphens. It is a convention. A second marker was rejected, as were moving the row assignment past the marker and feeding row through a helper driven there. A new input feeding only a property register was removed. An input used only in an assertion with no graph edge stayed as an isolated port. The filter can check only dependencies present in the graph.

## Trials and versions

- On macOS arm64, kirimasim 0.7.5 and Node.js 26.13.1, all nine [unit tests](../../tests/test_schematic.py) passed and all four regenerated files matched byte for byte. With Node.js off PATH and KIRIMA_TOOLS unset, `--check` printed `4 schematics are up to date`. The full `generated` target also passed with only kirimasim-regress in KIRIMA_TOOLS. Without that tool some workbook checks could not run and the result was PART.
- Changing the source of the read counter from rd to wr, selecting a different row slice, changing the FIFO width to one bit, and editing a visible SVG label each gave exit 1. Moving lines and changing only the property logic gave 0 as expected.
- Changing the read counter from addition to subtraction or changing the clock edge of mc_init to falling gave 0. Widening `line` from [29:4] to [30:4] changed the instance port size from 26 to 27. The selected bits and graph stayed the same and the check returned 0. Changing only the renderer's wire colour also gave 0.
- The [lock](../../tools.lock.json) and [plan export](../../vplan/ddr_mc_plan.toml) agree on the extension commit. The [v0.1.0 release](https://github.com/kurochan001/kirimasim-vscode/releases/tag/v0.1.0) resolves to `4330615b9feba48fc662d059e9035d82dbac4cfb`. Its [manifest](https://github.com/kurochan001/kirimasim-vscode/blob/v0.1.0/package.json) lists `Apache-2.0 WITH LLVM-exception` and elkjs 0.12.2. The [npm metadata](https://registry.npmjs.org/elkjs/0.12.2), installed manifest and extension lock agree on the version and `EPL-2.0 OR GPL-3.0-or-later`. The lowercase “or” conveys the same choice in the free text of built_with. Use uppercase “OR” to quote the package identifier exactly.
- The local copies and logs are in `work/review-371760e/`. I used the installed dependencies. A fresh installation, Linux and full CI were not run here. Repeat the setup in finding 5 and compare the four outputs on Linux to check reproducibility there.

## Second look on 2026-12-29

Codex · `172bc60dd01eff00f26b24256061a3af01a5d0cd`

The two missed checks are fixed. The changes for points 3–5 cover the earlier examples. One paragraph in both languages still needs a qualification.

### 6. Scope of the check

[D2](d2-rtl.md#schematics) line 59. I suggest “The schematic part of `generated` runs `python3 scripts/schematic.py --check` with kirimasim. It needs neither Node.js nor kirimasim-vscode. It checks the filtered graph, including the order of its nodes and edges, and the SVG body against their separate stored sums. An RTL change can pass if it leaves that graph unchanged.”

- With Node.js off PATH and KIRIMA_TOOLS unset, the command reported four current schematics and exited 0. The whole `python3 tools/local_ci.py --strict --only generated` gave PART and exit 1. The [item workbook templates](../../scripts/dv.py) at lines 302–303 also need kirimasim-regress. Providing only that tool under KIRIMA_TOOLS gave a pass.
- Swapping the two independent assignments to row and ba on [mc_map lines 19–20](../../rtl/mc_map.sv) kept the same nodes and connections, including attributes and multiplicities. It changed the order in the [graph](../../scripts/schematic.py) at lines 93–95 and 109–110. The check returned 1 and redrawing changed the SVG body. This is useful behaviour. Keep the order in the check. Changing the counter operator or the clock edge separately still gave 0. Changing the read counter input or the row slice gave 1.

### Reproduction of points 1–5

- All 10 [unit tests](../../tests/test_schematic.py) passed. Running the same tests with the earlier script gave seven failures. In copies of the real mc_map SVG, an extra first line, a missing licence, the wrong block name, a blank between header lines, a trailing blank and a changed label each gave exit 1 in both checks. The [whole-file comparison](../../scripts/schematic.py) uses text. Converting LF to CRLF alone gave 0.
- The [generated check](../../tools/local_ci.py) at lines 158–159 failed when I removed the SVG, the script or both. Restoring them gave a pass.
- The notes on coincident lines and FIFO sizes agree with the RTL. The manual's pin matches doctor. The handoff points to the commands and excludes both reviews from the D4 sessions. In a fresh local clone of the pinned extension I ran the documented npm command with the offline cache. The elkjs version and licence matched the lock. All four SVGs regenerated there matched the committed files byte for byte.
- I used macOS arm64, kirimasim 0.7.5 and Node.js 26.13.1. The trials and logs are in `work/review-172bc60/`. I did not repeat full CI or test Linux. The same commands and file comparison can be run there.
