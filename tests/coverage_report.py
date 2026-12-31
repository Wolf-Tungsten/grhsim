"""End-to-end checks of the installed command-line interface."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


TOOL = Path(__file__).resolve().parents[1] / "bin/grhsim-coverage"
HEADER = "site\tkind\tsource\tarm\tinstance\tfrom\tto\thits\n"


class ReportTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.data = self.root / "run.dat"
        self.rtl = self.root / "Core.sv"
        self.rtl.write_text("module Core; // <script>&\nif (a) x = 1;\nendmodule\n")
        (self.root / "Full.v").write_text("wire a = 1;\n")
        self.records = [
            (0, "line", "Core.sv:2:1", "-", "u0", "-", "-", 0),
            (1, "line", "Core.sv:2:1", "-", "u1", "-", "-", 4),
            (2, "branch", "Core.sv:2:1", "true", "u0", "-", "-", 0),
            (3, "branch", "Core.sv:2:1", "false", "u0", "-", "-", 0),
            (4, "branch", "Core.sv:2:1", "true", "u1", "-", "-", 1),
            (5, "branch", "Core.sv:2:1", "false", "u1", "-", "-", 3),
            (6, "line", "Full.v:1:1", "-", "u", "-", "-", 1),
        ]

    def save(self, records, path=None):
        with (path or self.data).open("w") as stream:
            stream.write(HEADER)
            for row in records:
                print(*row, file=stream, sep="\t")

    def report(self, *args, fail=False):
        result = subprocess.run([TOOL, *args, self.data], cwd=self.root,
                                capture_output=True, text=True)
        if fail:
            self.assertNotEqual(result.returncode, 0)
            self.assertNotIn("Traceback", result.stderr)
            return result.stderr
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout

    def test_default_and_all(self):
        self.save(self.records)
        output = self.report("--annotate", "miss", "--html", "html")
        self.assertIn("2/2  100.00%", output)
        self.assertIn("2/4  50.00%", output)
        self.assertFalse((self.root / "miss/Full_annotated.v").exists())
        listing = (self.root / "miss/Core_annotated.sv").read_text().splitlines()
        self.assertEqual(len(listing), 3)
        self.assertTrue(listing[1].lstrip().startswith("4  if"))
        self.assertIn("1/4 (25.00000%)", listing[1])
        self.assertIn("0/0 (n/a)", listing[1])
        index = (self.root / "html/index.html").read_text()
        self.assertIn("source-1.html#L2", index)
        self.assertIn("Full.v", index)
        page = (self.root / "html/source-1.html").read_text()
        self.assertIn("Instance breakdown (2)", page)
        self.assertIn("&lt;script&gt;&amp;", page)
        self.assertIn("75.00000%", page)
        self.assertNotIn("<script>", page)
        self.report("--annotate", "all", "--annotate-all")
        self.assertTrue((self.root / "all/Full_annotated.v").is_file())
        self.report("--annotate", "higher", "--annotate-min", "2")
        self.assertIn("%1 ", (self.root / "higher/Full_annotated.v").read_text())

    def test_statement_columns(self):
        self.save(self.records + [
            (7, "line", "Core.sv:2:8", "-", "u0", "-", "-", 0),
            (8, "line", "Core.sv:2:8", "-", "u1", "-", "-", 0),
            (9, "continuous", "Core.sv:1:8", "-", "u1", "-", "-", 5),
        ])
        text = self.report("--json", "out.json", "--html", "html", "--annotate", "miss",
                           "--lcov", "out.info", "--merge", "all.dat", "--missing")
        self.assertIn("miss Core.sv 2 8", text)
        report = json.loads((self.root / "out.json").read_text())
        self.assertEqual(report["summary"]["lines"], {"covered": 2, "total": 3})
        core = report["files"][0]
        self.assertEqual(core["line_hits"], {"2": 4})
        self.assertEqual(core["uncovered_lines"], [2])
        self.assertEqual(core["line_points"], [
            {"line": 2, "column": 1, "hits": 4, "covered": True},
            {"line": 2, "column": 8, "hits": 0, "covered": False},
        ])
        self.assertIn("DA:2,0", (self.root / "out.info").read_text())
        self.assertIn("line col 8: 0", (self.root / "miss/Core_annotated.sv").read_text())
        self.assertIn(">1/2</td>", (self.root / "html/source-1.html").read_text())
        self.assertIn("3/4  75.00%", self.report("--include-continuous", "all.dat"))

    def test_continuous_only(self):
        self.save([(0, "continuous", "Core.sv:1:1", "-", "u", "-", "-", 2)])
        self.assertIn("0/0  n/a", self.report("--json", "out.json", "--html", "html"))
        self.assertIn("1/1  100.00%", self.report("--include-continuous"))
        self.report("--json", "Core.sv", fail=True)

    def test_toggle_and_condition(self):
        rows = self.records + [
            (7, "toggle", "Core.sv:1:2", "q[128]:0->1", "u", "-", "-", 2),
            (8, "toggle", "Core.sv:1:2", "q[128]:1->0", "u", "-", "-", 0),
            (9, "condition", "Core.sv:2:5", "true", "u", "-", "-", 1),
            (10, "condition", "Core.sv:2:5", "false", "u", "-", "-", 3),
        ]
        self.save(rows)
        self.save(rows, self.root / "other.dat")
        output = self.report("--html", "web", "--json", "out.json", "--annotate", "miss",
                             "--merge", "merged.dat", "--missing", "--annotate-min", "3", "other.dat")
        self.assertIn("q[128]:1->0", output)
        data = json.loads((self.root / "out.json").read_text())
        for name in ("toggles", "conditions"):
            self.assertEqual(data["summary"][name], {"covered": 1, "total": 2})
        self.assertEqual(data["summary"]["branches"], {"covered": 1, "total": 4})
        self.assertEqual(data["files"][0]["toggles"][0]["hits"], 4)
        self.assertIn("q[128]:0-&gt;1", (self.root / "web/source-1.html").read_text())
        self.assertIn("condition col 5", (self.root / "miss/Core_annotated.sv").read_text())

    def test_condition_patterns(self):
        rows = [(7, "condition", "Core.sv:2:5", "001", "u", "-", "-", 0),
                (8, "condition", "Core.sv:2:5", "010", "u", "-", "-", 2)]
        self.save(rows)
        self.report("--json", "out.json", "--html", "web")
        data = json.loads((self.root / "out.json").read_text())
        self.assertEqual(data["summary"]["conditions"], {"covered": 1, "total": 2})
        self.assertEqual({r["arm"] for r in data["files"][0]["conditions"]}, {"001", "010"})
        for arm in ("", "-", "--", "01x", "2"):
            self.save([(7, "condition", "Core.sv:2:5", arm, "u", "-", "-", 0)])
            self.assertIn("invalid", self.report(fail=True))

    def test_merge_and_machine(self):
        rows = self.records + [
            (7, "fsm", "-", "-", "u.phase", 0, "-", 1),
            (7, "fsm", "-", "-", "u.phase", 1, "-", 1),
            (7, "fsm", "-", "-", "u.phase", 0, 1, 1),
            (7, "fsm", "-", "-", "u.phase", 2, "?", 1),
            (8, "unavailable-line", "Core.sv:2:1", "-", "u", "lost <state>", "-", 0),
        ]
        self.save(rows)
        self.save(rows, self.root / "legacy.tsv")
        self.report("--html", "web", "--merge", "merged.dat", "--lcov", "c.info",
                    "--json", "out.json", "--expect-arc", "u.phase=1,0", "legacy.tsv")
        data = json.loads((self.root / "out.json").read_text())
        self.assertEqual(data["files"][0]["line_hits"], {"2": 8})
        self.assertEqual(data["states"][0]["hits"], 2)
        self.assertEqual(data["unexpected_states"], [{"instance": "u.phase", "state": 2, "hits": 2}])
        self.assertEqual(data["observed_arcs"], [{"instance": "u.phase", "from": 0, "to": 1, "hits": 2}])
        self.assertEqual(data["target_arcs"], [{"instance": "u.phase", "from": 1, "to": 0, "hits": 0}])
        index = (self.root / "web/index.html").read_text()
        for label in ("0/1 (0.00%)", "Unexpected states", "lost &lt;state&gt;", "Incomplete coverage"):
            self.assertIn(label, index)
        self.assertIn("DA:2,8", (self.root / "c.info").read_text())
        self.assertIn("2/8 (25.00000%)", (self.root / "web/source-1.html").read_text())
        self.assertIn("u.phase\t0\t1\t2", (self.root / "merged.dat").read_text())

    def test_same_basename_and_firrtl(self):
        records = []
        for i, file in enumerate(("a/unit.sv", "b/unit.sv", "Top.fir")):
            path = self.root / file
            path.parent.mkdir(exist_ok=True)
            path.write_text("line " + str(i) + "\n")
            records.append((i, "line", file + ":1:1", "-", "u", "-", "-", 0))
        self.save(records)
        self.report("--annotate", "txt", "--html", "web")
        copies = sorted((self.root / "txt").iterdir())
        self.assertEqual(len(copies), 2)
        self.assertEqual({f.read_text().strip().split()[-1] for f in copies}, {"0", "1"})
        self.assertIn("Top.fir", (self.root / "web/index.html").read_text())

    def test_json_without_sources(self):
        self.save(self.records + [
            (7, "line", "other/Core.sv:12:2", "-", "u2", "-", "-", 0),
            (8, "line", "other/Core.sv:3:1", "-", "u2", "-", "-", 0),
            (9, "unavailable-line", "other/Core.sv:9:1", "-", "u2", "DPI", "-", 0),
        ])
        self.rtl.unlink()
        self.report("--json", "report.json", "--annotate-min", "2")
        data = json.loads((self.root / "report.json").read_text())
        self.assertEqual(data["schema_version"], 1)
        self.assertEqual(data["minimum_hits"], 2)
        self.assertEqual(data["summary"]["lines"], {"covered": 1, "total": 4})
        self.assertEqual(data["summary"]["branches"], {"covered": 1, "total": 4})
        core, full, other = data["files"]
        self.assertEqual(core["path"], "Core.sv")
        self.assertEqual(core["line_hits"], {"2": 4})
        self.assertEqual(core["uncovered_lines"], [])
        self.assertEqual(full["uncovered_lines"], [1])
        self.assertEqual(other["path"], "other/Core.sv")
        self.assertEqual(other["uncovered_lines"], [3, 12])
        self.assertEqual(data["unavailable"][0]["reason"], "DPI")
        self.assertIsNone(core["branches"][0]["probability"])
        self.assertEqual(core["branches"][2], {
            "site": 4, "line": 2, "column": 1, "instance": "u1",
            "arm": "true", "hits": 1, "covered": False, "probability": 0.25,
        })

    def test_json_paths(self):
        self.save(self.records)
        for path in ("run.dat", "Core.sv", "web/index.html", "merged.dat", "c.info",
                     "txt/Core_annotated.sv"):
            self.report("--json", path, "--html", "web", "--annotate", "txt",
                        "--merge", "merged.dat", "--lcov", "c.info", fail=True)
        self.assertFalse((self.root / "web").exists())

    def test_bad_paths(self):
        self.save(self.records)
        self.report("--annotate-all", fail=True)
        self.report("--annotate-min", "0", fail=True)
        self.report("--html", "web", "--merge", "web/index.html", fail=True)
        original = self.rtl.read_bytes()
        (self.root / "Core_annotated.sv").symlink_to(self.rtl)
        self.report("--annotate", ".", fail=True)
        self.assertEqual(original, self.rtl.read_bytes())
        self.rtl.unlink()
        self.assertIn("missing RTL source", self.report("--html", "web", fail=True))
        self.report("--missing")

    def test_fsm_only(self):
        self.save([(0, "fsm", "-", "-", "state", 0, "-", 1),
                   (0, "fsm", "-", "-", "state", 1, "-", 0)])
        self.report("--html", "fsm", "--json", "fsm.json", "--expect-arc", "state=0,1")
        data = json.loads((self.root / "fsm.json").read_text())
        self.assertEqual(data["files"], [])
        self.assertEqual(data["minimum_hits"], 1)
        self.assertEqual(data["summary"]["states"], {"covered": 1, "total": 2})
        self.assertEqual(data["summary"]["target_arcs"], {"covered": 0, "total": 1})
        index = (self.root / "fsm/index.html").read_text()
        self.assertIn("1/2 (50.00%)", index)
        self.assertIn("0/1 (0.00%)", index)
        self.assertNotIn("source-1.html", index)


if __name__ == "__main__":
    unittest.main()
