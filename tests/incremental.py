"""Check incremental generation against a clean invocation of the same CLI."""

import json
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest

CLI = sys.argv.pop(1)
FIRRTL = """FIRRTL version 6.0.0
circuit Top :
  module Leaf :
    input data : UInt<8>
    output out : UInt<8>
    connect out, not(data)
  public module Top :
    input data : UInt<8>
    output out : UInt<8>
    inst child of Leaf
    connect child.data, data
    connect out, child.out
"""
RESET = """FIRRTL version 6.0.0
circuit Top :
  module Leaf :
    input clock : Clock
    input rst : Reset
    input data : UInt<8>
    output out : UInt<8>
    regreset value : UInt<8>, clock, rst, UInt<8>(0)
    connect value, data
    connect out, value
  public module Top :
    input clock : Clock
    input rst : UInt<1>
    input data : UInt<8>
    output out : UInt<8>
    inst child of Leaf
    connect child.clock, clock
    connect child.rst, rst
    connect child.data, data
    connect out, child.out
"""


class IncrementalTest(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.source = self.root / "top.fir"
        self.source.write_text(FIRRTL)
        self.model = self.root / "model"
        self.snapshot = self.model / ".grhsim-incr"

    def generate(self, *args, clean=False, failure=False, inputs=("top.fir",)):
        command = [CLI, "--cc", "--top-module", "Top", "--Mdir", "clean" if clean else "model"]
        if not clean:
            command.append("--incr")
        process = subprocess.run([*command, *args, *inputs], cwd=self.root, text=True,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(process.returncode != 0, failure, process.stdout)
        return process.stdout

    def files(self, directory):
        return {path.name: path.read_bytes() for path in directory.iterdir() if path.is_file()}

    def simulate_inverted_data(self, name="simulation"):
        simulation = self.root / name
        shutil.copytree(self.model, simulation, ignore=shutil.ignore_patterns(".grhsim-incr"))
        subprocess.run(["make", "-C", str(Path(__file__).resolve().parents[1]), "test-incr-model",
                        f"INCR_MODEL={simulation}", f"GRHSIM_BIN={CLI}"], check=True)

    def compare(self, *args, **kwargs):
        self.generate(*args, clean=True, **kwargs)
        self.assertFalse((self.root / "clean/.grhsim-incr").exists())
        self.assertEqual(self.files(self.model), self.files(self.root / "clean"))

    def test_edit(self):
        self.generate()
        original = self.files(self.model)
        self.compare()
        header = self.model / "grhsim_Top.hpp"
        stamp = header.stat().st_mtime_ns
        self.assertIn("incremental hit", self.generate())
        self.assertEqual(stamp, header.stat().st_mtime_ns)
        self.source.write_text(FIRRTL.replace("not(data)", "data"))
        self.assertIn("reused 1/2", self.generate())
        self.assertNotEqual(original, self.files(self.model))
        self.compare()
        self.source.write_text(FIRRTL.replace("UInt<8>", "UInt<6>"))
        self.assertIn("reused 0/2", self.generate())
        self.compare()
        self.assertNotIn("incremental hit", self.generate("--trace-fst"))
        self.compare("--trace-fst")

    def test_reset_inference(self):
        self.source.write_text(RESET)
        self.generate()
        self.source.write_text(RESET.replace("child.rst, rst", "child.rst, asAsyncReset(rst)"))
        log = self.generate()
        self.assertIn("reused 1/2", log)
        self.assertNotIn("lowered FIRRTL", log)
        self.compare()
        self.source.write_text(RESET)
        log = self.generate()
        self.assertIn("reused 1/2", log)
        self.assertNotIn("lowered FIRRTL", log)
        self.compare()

    def test_full_reset_replanning(self):
        # Only the circuit annotations change. The child gains and loses a
        # synthesized reset port without any edit to its module text.
        source = RESET.replace("    input rst : Reset\n", "").replace(
            "    connect child.rst, rst\n", "").replace(
            "regreset value : UInt<8>, clock, rst, UInt<8>(0)", "reg value : UInt<8>, clock")
        reset = {"class": "circt.FullResetAnnotation", "target": "~|Top>rst", "resetType": "sync"}
        exclude = {"class": "circt.ExcludeFromFullResetAnnotation", "target": "~|Leaf"}
        for annotations in ([], [reset], [reset, exclude], [reset], []):
            with self.subTest(annotations=annotations):
                header = "circuit Top :%[" + json.dumps(annotations) + "]"
                self.source.write_text(source.replace("circuit Top :", header))
                self.generate()
                self.compare()

    def test_lowered_graph(self):
        source = RESET
        self.source.write_text(source)
        self.generate()
        self.assertTrue((self.snapshot / "modules.pack").is_file())
        edited = source.replace("child.data, data", "child.data, not(data)")
        self.source.write_text(edited)
        self.assertIn("reused 1 lowered FIRRTL", self.generate())
        self.compare()
        self.source.write_text(edited.replace("child.rst, rst", "child.rst, asAsyncReset(rst)"))
        log = self.generate()
        self.assertIn("reused 1/2", log)
        self.assertNotIn("lowered FIRRTL", log)
        self.compare()
        pack = self.snapshot / "modules.pack"
        pack.write_bytes(pack.read_bytes()[:-1])
        self.source.write_text(source.replace("child.rst, rst", "child.rst, asAsyncReset(rst)"))
        self.assertNotIn("lowered FIRRTL", self.generate())
        self.assertTrue(all(self.packed_graphs()))
        self.compare()

    def test_cover_position(self):
        source = RESET.replace("    connect value, data",
                               '    cover(clock, bits(data, 0, 0), UInt<1>(1), "hit")\n    connect value, data')
        self.source.write_text(source)
        self.generate()
        extra = "  module Extra :\n    input in : UInt<8>\n    skip\n"
        self.source.write_text(source.replace("  module Leaf", extra + "  module Leaf"))
        log = self.generate()
        self.assertIn("reused 2 lowered FIRRTL", log)
        self.assertIn("top.fir:12:5", log)
        self.assertIn("cover uses a simulation hit trace", log)
        self.compare()

    def test_mixed_debug(self):
        self.source.write_text(FIRRTL.replace("module Leaf", "extmodule Leaf").replace(
            "connect out, not(data)", "defname = Leaf"))
        leaf = self.root / "leaf.sv"
        leaf.write_text("module Leaf(input [7:0] data, output [7:0] out); assign out = data; endmodule\n")
        args = ("--trace-all",)
        inputs = ("top.fir", "leaf.sv")
        self.generate(*args, inputs=inputs)
        self.assertIn("incremental hit", self.generate(*args, inputs=inputs))
        leaf.write_text(leaf.read_text().replace("out = data", "out = ~data"))
        self.assertIn("reused 2/2", self.generate(*args, inputs=inputs))
        self.compare(*args, inputs=inputs)

    def test_relink_cached_parent(self):
        source = FIRRTL
        self.source.write_text(source)
        self.generate()
        original = self.files(self.model)
        self.source.write_text(source.replace("not(data)", "data"))
        self.assertIn("reused 1 lowered FIRRTL", self.generate())
        self.assertNotEqual(original, self.files(self.model))
        self.compare()
        self.source.write_text(source.replace("    connect out, not(data)", "    skip\n    connect out, not(data)"))
        log = self.generate()
        self.assertIn("reused 1/2", log)
        self.assertIn("reused 1 lowered FIRRTL", log)
        self.compare()

    def test_module_insertion(self):
        self.generate()
        extra = "  module Other :\n    input in : UInt<8>\n    skip\n"
        self.source.write_text(FIRRTL.replace("  module Leaf", extra + "  module Leaf"))
        self.assertIn("reused 2/3", self.generate())
        self.compare()
        self.source.write_text(FIRRTL.replace("input data : UInt<8>", "input data : UInt<7>", 1))
        self.assertIn("reused 0/2", self.generate())
        self.compare()

    def test_flat_checkpoint(self):
        source = FIRRTL.replace("    connect out, child.out", """    node first = add(child.out, data)
    node second = add(child.out, data)
    connect out, bits(xor(first, second), 7, 0)""")
        self.source.write_text(source)
        self.generate()
        checkpoint = self.snapshot / "share.cse"
        self.assertTrue(checkpoint.is_file())
        self.source.write_text(source.replace("not(data)", "data"))
        self.assertRegex(self.generate(), r"revalidated [1-9][0-9]* flat CSE")
        self.compare()
        self.source.write_text(source.replace("second = add", "second = sub"))
        self.generate()
        self.compare()
        checkpoint.write_bytes(b"truncated")
        self.source.write_text(source)
        self.assertNotIn("revalidated", self.generate())
        self.compare()

    def test_local_simplification(self):
        source = RESET.replace("    connect value, data",
                               "    connect value, not(or(not(data), not(data)))")
        self.source.write_text(source)
        self.assertRegex(self.generate(), r"local FIRRTL CSE eliminated [1-9]")
        self.assertTrue((self.snapshot / "modules.pack").is_file())
        original = self.files(self.model)
        parent = source.replace("child.data, data", "child.data, not(data)")
        self.source.write_text(parent)
        self.assertRegex(self.generate(), r"eliminated 0 operations, reused [1-9]\d* simplified")
        self.assertNotEqual(original, self.files(self.model))
        self.simulate_inverted_data()
        self.source.write_text(source)
        self.assertIn("reused 1 lowered FIRRTL", self.generate())
        self.assertEqual(original, self.files(self.model))
        changed = parent.replace("not(or(not(data), not(data)))", "not(data)")
        self.source.write_text(changed)
        self.assertNotIn("reused 1 lowered FIRRTL", self.generate())
        self.compare()
        self.assertNotIn("local FIRRTL CSE", self.generate("--trace-fst"))

    def test_shared_literal_after_cheapen(self):
        # The first cheapen exposes not(0). Its zero is also the reset value,
        # so S-12 keeps the shared boundary after round one. Both layouts
        # must initialize correctly and agree for every input.
        source = RESET.replace("    connect value, data",
                               "    connect value, xor(data, not(and(data, UInt<8>(0))))")
        self.source.write_text(source)
        (self.root / "extra.sv").write_text("module Extra; endmodule\n")
        inputs = ("top.fir", "extra.sv")
        self.assertRegex(self.generate(inputs=inputs), r"local FIRRTL CSE eliminated [1-9]")
        delayed = self.files(self.model)
        self.simulate_inverted_data()

        # The same expression with two literal inputs folds in round one.
        self.source.write_text(source.replace("and(data,", "and(UInt<8>(0),"))
        self.generate(inputs=inputs)
        self.assertNotEqual(delayed, self.files(self.model))
        self.simulate_inverted_data("first-round")

    def test_mixed_local_constants(self):
        source = FIRRTL.replace("    connect out, not(data)",
                                "    node transformed = xor(and(not(data), UInt<8>(13)), or(not(data), UInt<8>(13)))"
                                "\n    connect out, transformed")
        self.source.write_text(source)
        (self.root / "extra.sv").write_text("module Extra; endmodule\n")
        inputs = ("top.fir", "extra.sv")
        # Both not(data) and the known literal 13 are shared.
        self.assertIn("eliminated 2 operations", self.generate(inputs=inputs))
        original = self.files(self.model)
        parent = source.replace("child.data, data", "child.data, not(data)")
        self.source.write_text(parent)
        self.assertIn("reused 1 lowered FIRRTL", self.generate(inputs=inputs))
        self.assertNotEqual(original, self.files(self.model))
        self.source.write_text(source)
        self.assertIn("reused 1 lowered FIRRTL", self.generate(inputs=inputs))
        self.assertEqual(original, self.files(self.model))
        distinct = source.replace("and(not(data),", "and(data,")
        self.source.write_text(distinct)
        self.assertRegex(self.generate(inputs=inputs), r"eliminated 1 operations, reused [1-9]\d* simplified")
        self.source.write_text(distinct.replace("and(data, UInt<8>(13))", "and(data, UInt<8>(12))"))
        self.assertRegex(self.generate(inputs=inputs), r"eliminated 0 operations, reused [1-9]\d* simplified")
        self.compare(inputs=inputs)

    def packed_graphs(self):
        pack = (self.snapshot / "modules.pack").read_bytes()
        self.assertFalse(list(self.snapshot.glob("module-*.grh")))
        magic, count = struct.unpack_from("=8sQ", pack)
        self.assertEqual(magic, b"GRHPACK1")
        end = 16 + 32 * count
        graphs = []
        for index in range(count):
            offset, length, _, _ = struct.unpack_from("=QQQQ", pack, 16 + 32 * index)
            self.assertEqual(offset, end)
            end += length
            graphs.append(pack[offset:end])
        self.assertEqual(end, len(pack))
        return graphs

    def test_graph_relocation(self):
        source = FIRRTL
        self.source.write_text(source)
        self.generate()
        self.assertTrue((self.snapshot / "modules.pack").is_file())
        before = self.packed_graphs()
        self.assertEqual(len(before), 2)
        self.assertTrue(all(before))
        extra = "  module Extra :\n    input in : UInt<8>\n    skip\n"
        self.source.write_text(source.replace("  module Leaf", extra + "  module Leaf"))
        self.assertIn("reused 2 lowered FIRRTL", self.generate())
        self.assertEqual(self.packed_graphs(), [b"", *before])
        self.compare()
        self.source.write_text(source.replace("child.data, data", "child.data, not(data)"))
        self.assertIn("reused 1 lowered FIRRTL", self.generate())
        self.compare()

    def test_reject_unowned_cache(self):
        self.snapshot.mkdir(parents=True)
        other = self.snapshot / "my-file"
        other.write_text("keep")
        self.assertIn("unrecognized snapshot", self.generate(failure=True))
        self.assertEqual(other.read_text(), "keep")

    def test_no_stale_library(self):
        library = self.root / "lib"
        library.mkdir()
        (self.root / "top.sv").write_text("module Top(input a, output y); Leaf inst(a, y); endmodule\n")
        leaf = library / "Leaf.sv"
        leaf.write_text("module Leaf(input a, output y); assign y = a; endmodule\n")
        args = ("-y", "lib")
        inputs = ("top.sv",)
        self.generate(*args, inputs=inputs)
        original = self.files(self.model)
        leaf.write_text("module Leaf(input a, output y); assign y = ~a; endmodule\n")
        self.assertNotIn("incremental hit", self.generate(*args, inputs=inputs))
        self.assertNotEqual(original, self.files(self.model))
        self.compare(*args, inputs=inputs)

    def test_inferred_width(self):
        source = FIRRTL.replace("output out : UInt<8>", "output out : UInt", 1)
        self.source.write_text(source)
        self.generate()
        self.source.write_text(source.replace("not(data)", "bits(data, 3, 0)"))
        log = self.generate()
        self.assertIn("reused 1/2", log)
        self.assertNotIn("lowered FIRRTL", log)
        self.compare()

    def test_driven_width(self):
        source = FIRRTL.replace("input data : UInt<8>", "input data : UInt", 1)
        self.source.write_text(source)
        self.generate()
        self.source.write_text(source.replace("child.data, data", "child.data, bits(data, 3, 0)"))
        log = self.generate()
        self.assertIn("reused 1/2", log)
        self.assertNotIn("lowered FIRRTL", log)
        self.compare()

        # The next edit keeps the new inferred input and must replay the
        # wider-to-narrower transition without lowering the child again.
        self.source.write_text(self.source.read_text().replace("    inst", "    skip\n    inst"))
        self.assertIn("reused 1 lowered FIRRTL", self.generate())
        self.compare()

    def test_external_binding_change(self):
        source = FIRRTL.replace("module Leaf", "extmodule Leaf").replace("connect out, not(data)", "defname = A")
        self.source.write_text(source)
        (self.root / "leaf.sv").write_text(
            "module A(input [7:0] data, output [7:0] out); assign out = data; endmodule\n"
            "module B(input [7:0] data, output [7:0] out); assign out = ~data; endmodule\n")
        inputs = ("top.fir", "leaf.sv")
        self.generate(inputs=inputs)
        original = self.files(self.model)
        self.source.write_text(source.replace("defname = A", "defname = B"))
        self.assertNotIn("lowered FIRRTL", self.generate(inputs=inputs))
        self.assertNotEqual(original, self.files(self.model))
        self.compare(inputs=inputs)

    def test_failure_and_damage(self):
        self.generate()
        previous = self.files(self.snapshot)
        model = self.files(self.model)
        self.source.write_text(FIRRTL.replace("not(data)", "missing"))
        self.generate(failure=True)
        self.assertEqual(previous, self.files(self.snapshot))
        self.assertEqual(model, self.files(self.model))
        self.source.write_text(FIRRTL)
        self.assertIn("incremental hit", self.generate())
        for path in (self.snapshot / "modules.pack", self.snapshot / "interfaces.idx", self.snapshot / "00000.fir",
                     self.snapshot / "state.json", self.model / "grhsim_Top.hpp"):
            path.write_text("bad")
            self.assertNotIn("incremental hit", self.generate())
            self.assertEqual(self.files(self.model), model)
            self.assertEqual(self.files(self.snapshot), previous)

    def test_lists_and_sv(self):
        for name in ("first", "second"):
            (self.root / name).mkdir()
        (self.root / "files.f").write_text("-F first/sources.f second/mod.sv\n")
        (self.root / "first/sources.f").write_text("mod.sv\n")
        (self.root / "first/mod.sv").write_text("module Leaf(input a, output y); assign y = a; endmodule\n")
        (self.root / "second/mod.sv").write_text("module Top(input a, output y); Leaf inst(a, y); endmodule\n")
        inputs = ("-F", "files.f")
        self.generate(inputs=inputs)
        state = json.loads((self.snapshot / "state.json").read_text())
        self.assertEqual(len(state["sources"]), 4)
        for name, record in state["sources"].items():
            self.assertEqual(Path(name).read_bytes(), (self.snapshot / record["file"]).read_bytes())
        self.assertIn("incremental hit", self.generate(inputs=inputs))
        self.assertNotIn("incremental hit", self.generate("-DOTHER", inputs=inputs))
        self.compare("-DOTHER", inputs=inputs)

    def test_statistics_are_recreated(self):
        args = ("--simplify-stats", "stats.json")
        self.generate(*args)
        stats = self.root / "stats.json"
        self.assertTrue(stats.stat().st_size)
        stats.unlink()
        self.assertNotIn("incremental hit", self.generate(*args))
        self.assertTrue(stats.stat().st_size)

    def test_shadowed_include(self):
        (self.root / "top.sv").write_text('module Top(input a, output y);\n`include "logic.svh"\nendmodule\n')
        for name in ("first", "second"):
            (self.root / name).mkdir()
        (self.root / "second/logic.svh").write_text("assign y = a;\n")
        inputs = ("top.sv",)
        args = ("-I", "first", "-I", "second")
        self.generate(*args, inputs=inputs)
        original = self.files(self.model)
        (self.root / "first/logic.svh").write_text("assign y = ~a;\n")
        self.assertNotIn("incremental hit", self.generate(*args, inputs=inputs))
        self.assertNotEqual(original, self.files(self.model))
        self.compare(*args, inputs=inputs)

    def test_include(self):
        (self.root / "top.sv").write_text('module Top(input a, output y);\n`include "logic.svh"\nendmodule\n')
        include = self.root / "logic.svh"
        include.write_text("assign y = a;\n")
        inputs = ("top.sv",)
        self.generate(inputs=inputs)
        self.assertIn("incremental hit after dependency resolution", self.generate(inputs=inputs))
        self.assertIn(str(include), json.loads((self.snapshot / "state.json").read_text())["sources"])
        include.write_text("assign y = ~a;\n")
        self.assertNotIn("incremental hit", self.generate(inputs=inputs))
        self.compare(inputs=inputs)


if __name__ == "__main__":
    unittest.main()
