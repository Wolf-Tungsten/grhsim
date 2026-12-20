"""End-to-end checks of the installed command-line interface."""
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
                    "--expect-arc", "u.phase=1,0", "legacy.tsv")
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
        self.report("--html", "fsm", "--expect-arc", "state=0,1")
        index = (self.root / "fsm/index.html").read_text()
        self.assertIn("1/2 (50.00%)", index)
        self.assertIn("0/1 (0.00%)", index)
        self.assertNotIn("source-1.html", index)


if __name__ == "__main__":
    unittest.main()
