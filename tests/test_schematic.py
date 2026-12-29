# Copyright (c) 2026 The kirimasim-uvm-ddr Authors
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Tests of scripts/schematic.py: what makes a drawing old, and what it shows. No tool is needed."""

from __future__ import annotations

import copy
import sys
import unittest
import xml.etree.ElementTree as ElementTree
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))

import schematic  # noqa: E402
import toolchain  # noqa: E402

ENDS = {"small.sv": 10}
DATA = {"graphs": [{"definition": "small", "nodes": [
    {"kind": "port", "name": "a<b", "direction": "input", "location": {"file": "small.sv", "line": 3}},
    {"kind": "register", "name": "q", "value": "2'h1", "location": {"file": "small.sv", "line": 5}}],
    "edges": [{"from": 0, "to": 1, "signal": "a", "width": 1}, {"from": 0, "to": 1, "toPin": "event", "signal": "clk", "width": 4}]}]}
LAYOUT = {"placed": {"width": 200, "height": 60.4, "children": [
    {"id": "0", "x": 0, "y": 5, "width": 40, "height": 24, "ports": []},
    {"id": "1", "x": 100.26, "y": 0, "width": 60, "height": 44, "ports": [{"pin": "event", "x": 30, "y": 44}]}],
    "edges": [{"sections": [{"startPoint": {"x": 40, "y": 17}, "endPoint": {"x": 100, "y": 17}}], "junctionPoints": [{"x": 50, "y": 17}]},
              {"sections": [{"startPoint": {"x": 40, "y": 20}, "bendPoints": [{"x": 60, "y": 20}], "endPoint": {"x": 130, "y": 44}}]}]},
    "lines": [["a<b", ""], ["q", "2'h1"]]}


class Drawing(unittest.TestCase):
    def setUp(self) -> None:
        self.graph = schematic.graph_of(DATA, "small", ENDS)
        self.file = schematic.file_of("small", self.graph, schematic.drawing("small", self.graph, LAYOUT))

    def changed(self, change) -> dict:
        data = copy.deepcopy(DATA)
        change(data["graphs"][0])
        return schematic.graph_of(data, "small", ENDS)

    def test_it_is_an_svg_with_all_nodes_and_wires(self) -> None:
        root = ElementTree.fromstring(self.file)
        space = "{http://www.w3.org/2000/svg}"
        self.assertEqual([one.text for one in root.iter(f"{space}text")], ["a<b", "q", "2'h1"])
        self.assertEqual([one.get("points") for one in root.iter(f"{space}polyline")], ["40,17 100,17", "40,20 60,20 130,44"])
        self.assertEqual([one.get("stroke-width") for one in root.iter(f"{space}polyline")], ["1", "1.8"])
        self.assertEqual(len(list(root.iter(f"{space}path"))), 1)     # the mark of the clock

    def test_up_to_date(self) -> None:
        self.assertEqual(schematic.problem("small", self.graph, self.file), "")
        moved = self.changed(lambda graph: graph["nodes"][1]["location"].update(line=9))
        self.assertEqual(schematic.problem("small", moved, self.file), "")

    def test_a_change_of_the_design(self) -> None:
        for change in (lambda graph: graph["nodes"][1].update(name="r"), lambda graph: graph["edges"].pop(), lambda graph: graph["edges"][0].update(width=2),
                       lambda graph: graph["nodes"][1].update(kind="latch")):
            self.assertIn("not that of the RTL", schematic.problem("small", self.changed(change), self.file))

    def test_what_the_properties_use_is_left_out(self) -> None:
        def add(graph: dict) -> None:
            graph["nodes"][:0] = [{"kind": "port", "name": "rst_n", "direction": "input", "location": {"file": "small.sv", "line": 2}},
                                  {"kind": "register", "name": "seen_q", "location": {"file": "small.sv", "line": 12}}]
            for edge in graph["edges"]:
                edge.update({"from": edge["from"] + 2, "to": edge["to"] + 2})
            graph["edges"] += [{"from": 0, "to": 1, "signal": "rst_n", "width": 1}, {"from": 3, "to": 1, "signal": "q", "width": 2}]
        self.assertEqual(self.changed(add), self.graph)

        def use(graph: dict) -> None:
            add(graph)
            graph["edges"].append({"from": 1, "to": 3, "signal": "seen_q", "width": 1})
        with self.assertRaisesRegex(toolchain.ToolError, "q of the design uses seen_q"):
            self.changed(use)

    def test_a_port_that_nothing_uses_stays(self) -> None:
        port = {"kind": "port", "name": "spare", "direction": "input", "location": {"file": "small.sv", "line": 2}}
        self.assertEqual([node["name"] for node in self.changed(lambda graph: graph["nodes"].append(port))["nodes"]], ["a<b", "q", "spare"])

    def test_a_change_of_the_file(self) -> None:
        self.assertIn("by hand", schematic.problem("small", self.graph, self.file.replace(">q<", ">p<")))
        for content in (None, "", "<svg/>", "extra line\n" + self.file, "\n" + self.file, self.file.replace("-->\n<!--", "-->\n\n<!--")):
            with self.subTest(content and content[:20]):
                self.assertIn("no drawing", schematic.problem("small", self.graph, content))

    def test_a_change_of_the_first_lines(self) -> None:
        licence, rest = self.file.split("\n", 1)
        for content in (f"\n{rest}", f"{licence} \n{rest}", self.file.replace("from small,", "from other,")):
            with self.subTest(content[:20]):
                self.assertIn("first two lines", schematic.problem("small", self.graph, content))
        self.assertNotEqual(schematic.problem("small", self.graph, rest), "")     # without the licence
        self.assertNotEqual(schematic.problem("small", self.graph, self.file + "\n"), "")

    def test_no_graph(self) -> None:
        for data in ({}, {"graphs": []}, {"graphs": [{"definition": "small", "nodes": [], "edges": []}]}, {"graphs": DATA["graphs"] * 2}):
            with self.subTest(data), self.assertRaises(toolchain.ToolError):
                schematic.graph_of(data, "small", ENDS)
        with self.assertRaises(toolchain.ToolError):
            self.changed(lambda graph: graph["nodes"][1].update(kind="instance"))

    def test_the_exit_codes(self) -> None:
        with mock.patch.object(toolchain, "find_kirimasim", lambda: None), mock.patch("builtins.print"):
            self.assertEqual(schematic.main(["--check"]), 3)
        with mock.patch.object(schematic, "inspect", lambda block: self.graph), mock.patch("builtins.print"):
            self.assertEqual(schematic.main(["--check"]), 1)

    def test_every_block_is_in_the_list(self) -> None:
        for block in schematic.BLOCKS:
            self.assertTrue(schematic.design_ends(schematic.sources(block)))


if __name__ == "__main__":
    unittest.main()
