"""CLI and partition argument consistency for explicit and inferred layouts."""
import os
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch

cli = runpy.run_path(str(Path(__file__).resolve().parents[1] / "bin/grhsim"))


class Topology(unittest.TestCase):
    def test_explicit(self):
        for g, c in [(1, 1), (1, 8), (2, 8), (2, 2), (4, 8), (16, 16)]:
            spec = f"{g}x{c}"
            args = cli["argument_parser"]().parse_args([f"--threads={spec}", "--top-module", "dut"])
            self.assertEqual(cli["topology"](args.threads), (g, c))
            calls = {}
            cli["partition_model"](lambda name, *opts: calls.update({name: opts}), [], spec, "none")
            if g * c > 1:
                for step in ("cones", "merge"):
                    options = calls[f"grhsim-partition-{step}"]
                    self.assertIn(f"-cache-groups={g}", options)
                    self.assertIn(f"-group-cores={c}", options)
                    self.assertIn(f"-sim-threads={g*c}", options)

    def test_invalid(self):
        for value in ("-1", "0", "1x0", "0x1", "2x", "2x129", "257", "1x1x1"):
            with self.assertRaises(ValueError):
                cli["topology"](value)

    def test_flat(self):
        with patch.dict(os.environ, {"GRHSIM_CACHE_GROUPS": "2"}):
            self.assertEqual(cli["topology"](16), (2, 8))
            self.assertEqual(cli["topology"]("1x8"), (1, 8))
            with self.assertRaises(ValueError):
                cli["topology"](3)

    @unittest.skipUnless(hasattr(os, "sched_getaffinity"), "Linux affinity")
    def test_physical_cores(self):
        def read(path):
            cpu = int(path.parts[5][3:]) % 16
            return str(cpu // 8 if path.name == "shared_cpu_list" else cpu)
        with patch.dict(os.environ, {}, clear=True), patch.object(os, "sched_getaffinity", return_value=range(32)), \
                patch.object(Path, "read_text", read):
            self.assertEqual(cli["topology"](16), (2, 8))
            self.assertEqual(cli["topology"](8), (1, 8))
            self.assertEqual(cli["topology"](1), (1, 1))


if __name__ == "__main__":
    unittest.main()
