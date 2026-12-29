# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Draw the schematics of the small blocks, docs/diagrams/mc_schematic_<block>.svg.

    python3 scripts/schematic.py            draw them all again
    python3 scripts/schematic.py --check    see whether they are those of the RTL

kirimasim reads the block from the block list and writes what drives what (`kirimasim inspect --schematic`). kirimasim-vscode
and its library elkjs find a place for each node and wire, and this script draws them. The check needs kirimasim alone: each
file holds a sum of the graph it was made from and one of the drawing itself. The check does not draw. So it sees no change that
leaves the graph as it is, such as another operator or the other clock edge, and none of this script or of the layout: draw again
after those. Lines of the source do not count, so a new comment in the RTL makes no drawing old. Larger blocks have too many
wires to be read this way.

What a source has behind its line `// Properties ---` serves the assertions and covers alone. The drawings leave it out, with
the ports that nothing else uses. It is an error when the design uses something from there.
Exit codes: 0 done or up to date, 1 not up to date, 2 the command line is wrong, 3 a tool is missing.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tomllib
from html import escape
from pathlib import Path
from typing import Any, Sequence

import toolchain
from toolchain import ROOT, NotRun, ToolError

BLOCKS = ("mc_map", "mc_bank", "mc_refresh", "mc_init", "mc_errlog", "mc_stats", "sync_fifo")
EXTENSION = "kirimasim-vscode"
LICENCE = "Copyright (c) 2026 The kirimasim-uvm-ddr Authors. SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception"
MADE = re.compile(r"<!-- Made by scripts/schematic\.py from \S+, not by hand\. Graph ([0-9a-f]{64}), drawing ([0-9a-f]{64}) -->")
PROPERTIES = re.compile(r"\s*// Properties -{10,}")
# Runs in node with the directory of the extension as its argument. It reads the graph and writes the places and the texts
PLACE = """
const [dir] = process.argv.slice(1);
const graphs = require(dir + '/media/schematic/graph.js'), ELK = require(dir + '/node_modules/elkjs/lib/elk.bundled.js');
const graph = JSON.parse(require('fs').readFileSync(0, 'utf8'));
new ELK().layout(graphs.convert(graph)).then((placed) => console.log(JSON.stringify({ placed, lines: graph.nodes.map(graphs.lines) })))
  .catch((error) => { console.error(String(error)); process.exit(1); });
"""
MARGIN = 12
WIRE, NAME, SECOND, BLUE = "#8a8f98", "#1b1b1b", "#505050", "#1565c0"
FRAMES = {"port": ("#2e7d32", 1.2), "register": (BLUE, 2), "latch": (BLUE, 2), "comb": ("#c25e00", 1.2)}


def place_of(block: str) -> Path:
    return ROOT / f"docs/diagrams/mc_schematic_{block}.svg"


def sources(block: str) -> list[str]:
    with open(ROOT / "docs/strategy/blocks.toml", "rb") as file:
        found = [entry["sources"] for entry in tomllib.load(file)["block"] if entry["name"] == block]
    if not found:
        raise ToolError(f"{block} is not in docs/strategy/blocks.toml")
    return found[0]


def design_ends(files: Sequence[str]) -> dict[str, float]:
    """The line of each source at which its properties begin. A source without that line is all design."""
    found = {}
    for name in files:
        lines = [number for number, line in enumerate((ROOT / name).read_text(encoding="utf-8").split("\n"), 1) if PROPERTIES.match(line)]
        if len(lines) > 1:
            raise ToolError(f"{name} has {len(lines)} lines that begin its properties")
        found[name] = lines[0] if lines else float("inf")
    return found


def graph_of(data: dict[str, Any], block: str, ends: dict[str, float]) -> dict[str, Any]:
    """The nodes and edges of the design in the block, without the lines of the source."""
    found = [graph for graph in data.get("graphs", []) if graph.get("definition") == block]
    if len(found) != 1 or not found[0].get("nodes"):
        raise ToolError(f"kirimasim wrote no schematic of {block}")
    if any(node["kind"] == "instance" for node in found[0]["nodes"]):
        raise ToolError(f"{block} has blocks inside, which this script does not draw")
    nodes, edges = found[0]["nodes"], found[0]["edges"]
    beyond = {index for index, node in enumerate(nodes) if node["location"]["line"] > ends[node["location"]["file"]]}
    for edge in edges:
        if edge["from"] in beyond and edge["to"] not in beyond:
            raise ToolError(f"{block}: {nodes[edge['to']]['name']} of the design uses {nodes[edge['from']]['name']}, which stands behind the properties")
    kept_edges = [edge for edge in edges if edge["to"] not in beyond]
    used = {edge[end] for edge in kept_edges for end in ("from", "to")}
    lost = {edge["from"] for edge in edges if edge["to"] in beyond} - used
    kept = [index for index in range(len(nodes)) if index not in beyond and not (index in lost and nodes[index]["kind"] == "port")]
    return {"nodes": [{key: value for key, value in nodes[index].items() if key != "location"} for index in kept],
            "edges": [{**edge, "from": kept.index(edge["from"]), "to": kept.index(edge["to"])} for edge in kept_edges]}


def inspect(block: str) -> dict[str, Any]:
    kirimasim = toolchain.find_kirimasim()
    if kirimasim is None:
        raise NotRun("kirimasim is not found; set KIRIMASIM")
    done = subprocess.run([str(kirimasim), "inspect", f"--top={block}", "--depth=all", "--format=json", "--schematic", *sources(block)],
                          cwd=ROOT, capture_output=True, text=True, errors="replace", timeout=60)
    if done.returncode != 0:
        raise ToolError(f"kirimasim inspect of {block} ends with {done.returncode}: {done.stderr.strip()[-300:]}")
    return graph_of(json.loads(done.stdout), block, design_ends(sources(block)))


def sum_of(graph: dict[str, Any]) -> str:
    return hashlib.sha256(json.dumps(graph, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


def extension() -> tuple[Path, Path]:
    """node, and the extension at the pinned commit with its library."""
    node, home = shutil.which("node"), toolchain.find_repository(EXTENSION)
    if node is None:
        raise NotRun("node is not found; the drawing needs Node.js")
    if home is None:
        raise NotRun(f"{EXTENSION} is not found; set KIRIMA_TOOLS")
    pin = toolchain.load_lock()[EXTENSION]
    if toolchain.repository_commit(home) != pin["commit"]:
        raise ToolError(f"{EXTENSION} is not at the commit of tools.lock.json, {pin['commit'][:12]}")
    library = home / "node_modules/elkjs/package.json"
    if not library.is_file():
        raise NotRun(f"elkjs is missing; run npm ci --omit=dev --ignore-scripts in {EXTENSION}")
    version = json.loads(library.read_text(encoding="utf-8"))["version"]
    if not pin["built_with"]["elkjs"].startswith(f"{version},"):
        raise ToolError(f"elkjs is {version}, and tools.lock.json has {pin['built_with']['elkjs']}")
    return Path(node), home


def placed(graph: dict[str, Any], node: Path, home: Path) -> dict[str, Any]:
    done = subprocess.run([str(node), "-e", PLACE, str(home)], input=json.dumps(graph), capture_output=True, text=True, timeout=60)
    if done.returncode != 0:
        raise ToolError(f"no layout: {done.stderr.strip()[-300:]}")
    return json.loads(done.stdout)


def number(value: float) -> str:
    return f"{value:.1f}".removesuffix(".0")


def text(x: float, y: float, words: str, size: int, colour: str, anchor: str = "middle") -> str:
    return f'<text x="{number(x)}" y="{number(y)}" text-anchor="{anchor}" font-size="{size}" fill="{colour}">{escape(words)}</text>'


def drawing(block: str, graph: dict[str, Any], layout: dict[str, Any]) -> str:
    """The SVG behind its first lines."""
    found, lines = layout["placed"], layout["lines"]
    width, height = (int(found[side]) + 2 * MARGIN + 1 for side in ("width", "height"))
    out = [f'<rect width="{width}" height="{height}" fill="#ffffff"/>', f'<g transform="translate({MARGIN},{MARGIN})">']
    for edge, wire in zip(graph["edges"], found["edges"], strict=True):
        thick = "1.8" if int(edge.get("width") or 2) > 1 else "1"
        for section in wire.get("sections", []):
            points = [section["startPoint"], *section.get("bendPoints", []), section["endPoint"]]
            out.append(f'<polyline points="{" ".join(number(p["x"]) + "," + number(p["y"]) for p in points)}" fill="none" stroke="{WIRE}" stroke-width="{thick}"/>')
        out += [f'<circle cx="{number(p["x"])}" cy="{number(p["y"])}" r="2.2" fill="{WIRE}"/>' for p in wire.get("junctionPoints", [])]
    for box in found["children"]:
        node, (first, second) = graph["nodes"][int(box["id"])], lines[int(box["id"])]
        frame, stroke = FRAMES.get(node["kind"], ("#444444", 1.2))
        out.append(f'<g transform="translate({number(box["x"])},{number(box["y"])})">')
        corner = 11 if node["kind"] == "port" else 2
        out.append(f'<rect width="{number(box["width"])}" height="{number(box["height"])}" rx="{corner}" fill="#ffffff" stroke="{frame}" stroke-width="{stroke}"/>')
        out.append(text(box["width"] / 2, 15, first, 12, NAME))
        if second:
            out.append(text(box["width"] / 2, 29, second, 12, SECOND))
        out += [f'<path d="M{number(pin["x"] - 4)},{number(box["height"])}l4,-6l4,6" fill="none" stroke="{BLUE}"/>'
                for pin in box.get("ports", []) if pin.get("pin") == "event"]
        out.append("</g>")
    head = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}" role="img" '
            f'aria-label="Schematic of {escape(block)}" font-family="Menlo, Consolas, \'DejaVu Sans Mono\', monospace">')
    return "\n".join([head, *out, "</g>", "</svg>", ""])


def file_of(block: str, graph: dict[str, Any], body: str) -> str:
    """The whole file. The two comments stand first, where they are seen."""
    drawn = hashlib.sha256(body.encode()).hexdigest()
    return f"<!-- {LICENCE} -->\n<!-- Made by scripts/schematic.py from {block}, not by hand. Graph {sum_of(graph)}, drawing {drawn} -->\n{body}"


def problem(block: str, graph: dict[str, Any], content: str | None) -> str:
    """What is wrong with the file of a block, or nothing."""
    _, line, body = ((content or "").split("\n", 2) + ["", ""])[:3]
    if content == file_of(block, graph, body):  # the whole file, so that nothing can stand before or between its first lines
        return ""
    made = MADE.fullmatch(line)
    if made is None:
        return f"{block}: there is no drawing made by this script"
    if hashlib.sha256(body.encode()).hexdigest() != made[2]:
        return f"{block}: the drawing was changed by hand"
    return f"{block}: the first two lines were changed by hand" if made[1] == sum_of(graph) else f"{block}: the drawing is not that of the RTL"


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="schematic.py", description="Draw the schematics of the small blocks.")
    parser.add_argument("--check", action="store_true", help="write nothing, and see whether the drawings are up to date")
    options = parser.parse_args(argv)
    try:
        tools = None if options.check else extension()
        problems = []
        for block in BLOCKS:
            graph, path = inspect(block), place_of(block)
            if tools:
                path.write_text(file_of(block, graph, drawing(block, graph, placed(graph, *tools))), encoding="utf-8")
                print(f"{path.relative_to(ROOT)}: {len(graph['nodes'])} nodes, {len(graph['edges'])} wires")
            else:
                problems.append(problem(block, graph, path.read_text(encoding="utf-8") if path.is_file() else None))
    except NotRun as error:
        print(f"not run: {error}")
        return 3
    except (ToolError, subprocess.TimeoutExpired, ValueError, KeyError) as error:
        print(f"schematic.py: {error}", file=sys.stderr)
        return 1
    problems = [one for one in problems if one]
    if options.check:
        print("\n".join(problems + ["python3 scripts/schematic.py draws them again"]) if problems else f"{len(BLOCKS)} schematics are up to date")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
