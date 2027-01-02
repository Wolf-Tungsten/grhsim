"""CLI and partition argument consistency for explicit and inferred layouts."""
from contextlib import contextmanager, redirect_stderr, redirect_stdout
import io
import os
from pathlib import Path
import runpy
import unittest
from unittest.mock import Mock, patch

cli = runpy.run_path(str(Path(__file__).resolve().parents[1] / "bin/grhsim"))


class Topology(unittest.TestCase):
    def test_simplify_reuses_only_unchanged_suffix(self):
        for last_change in range(4):
            calls = []

            def run(name, *args):
                calls.append(name.split("-")[-1])
                return len(calls) == last_change + 1

            cli["simplify_model"](run, [], False)
            cycle = ["fold", "share", "cheapen", "state"]
            self.assertEqual(calls, cycle + cycle[:last_change + 1] + ["decode"])

    def test_shared_literals_only_before_first_share(self):
        session = Mock()
        session.history.return_value = [{"success": True, "changed": True}]
        cache = Mock()
        cache.hit_after_ingest.return_value = False
        with redirect_stdout(io.StringIO()):
            cli["generate"](session, "Top", {"sources": [{"language": "firrtl"}]}, "out", cache=cache)
        flag = "-gen-ingest-incremental-local=1"
        self.assertIn(flag, session.read_sources.call_args.kwargs["generation_args"])
        folds = [call.kwargs["args"] for call in session.run_pass.call_args_list
                 if call.args[0] == "grhsim-simplify-fold"]
        # 16 changing rounds, the final cleanup, reconstruction and partition.
        self.assertEqual(len(folds), 19)
        self.assertIn(flag, folds[0])
        for args in folds[1:]:
            self.assertNotIn(flag, args)

    def test_explicit(self):
        for g, c in [(1, 1), (1, 8), (2, 8), (2, 2), (4, 8), (16, 16), (64, 4)]:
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
        for value in ("-1", "0", "1x0", "0x1", "2x", "2x129", "257", "1x1x1", "65x1", "128x2"):
            with self.assertRaises(ValueError):
                cli["topology"](value)

    def test_ignores_legacy_override(self):
        with self.machine(range(16)), patch.dict(os.environ, {"GRHSIM_CACHE_GROUPS": "invalid"}):
            self.assertEqual(cli["topology"](16), (2, 8))
            self.assertEqual(cli["topology"]("1x8"), (1, 8))

    @contextmanager
    def machine(self, allowed, overrides=None):
        def entries(path, pattern):
            self.assertEqual(pattern, "index[0-9]*")
            return [path / name for name in ("index3", "index6", "index7")]

        def read(path):
            cpu = int(path.parts[5][3:])
            base = cpu % 64
            first = base // 8 * 8
            values = {
                "index3/level": "2",
                "index6/level": "3",
                "index6/type": "Instruction",
                "index7/level": "3",
                "index7/type": "Unified",
                "index7/shared_cpu_list": f"{first}-{first+7},{first+64}-{first+71}",
                "topology/thread_siblings_list": f"{base},{base+64}",
            }
            key = "/".join(path.parts[-2:])
            value = (overrides or {}).get((cpu, key), values[key])
            if value is None:
                raise FileNotFoundError(str(path))
            return value

        with patch.dict(os.environ, {}, clear=True), patch.object(
                os, "sched_getaffinity", return_value=set(allowed), create=True) as affinity, \
                patch.object(Path, "glob", entries), patch.object(Path, "read_text", read):
            yield affinity

    def test_physical_cores(self):
        with self.machine(range(128)):
            for total, expected in [(1, (1, 1)), (8, (1, 8)), (12, (2, 6)), (16, (2, 8)),
                                    (32, (4, 8)), (64, (8, 8)), (128, (1, 128))]:
                self.assertEqual(cli["topology"](total), expected)

    def test_sweep_workers(self):
        with self.machine([*range(16), *range(64, 72)]), patch.object(os, "cpu_count", return_value=24):
            workers = cli["physical_workers"](24)
            self.assertEqual(workers, 16)
            self.assertEqual(cli["physical_workers"](8), 8)
            session = Mock()
            session.history.return_value = [{"success": True, "changed": False}]
            with redirect_stdout(io.StringIO()):
                cli["generate"](session, "dut", {"sources": []}, "out", sim_threads="2x8",
                                sweep_workers=workers)
            calls = {}
            for call in session.run_pass.call_args_list:
                calls.setdefault(call.args[0], call.kwargs["args"])
            for step in ("fold", "share", "cheapen", "state"):
                self.assertIn("-threads=16", calls[f"grhsim-simplify-{step}"])
            self.assertIn("-threads=24", calls["hier-flatten"])
            self.assertIn("-threads=24", calls["grhsim-partition-merge"])
            self.assertIn("-sim-threads=16", calls["grhsim-partition-merge"])
        with self.machine(range(8), {(0, "topology/thread_siblings_list"): None}):
            self.assertEqual(cli["physical_workers"](24), 24)

    def test_affinity_and_smt(self):
        with self.machine([*range(8), *range(64, 72), *range(72, 76)]):
            self.assertEqual(cli["l3_capacities"](), [8, 4])
            self.assertEqual(cli["topology"](8), (1, 8))
            stderr = io.StringIO()
            with redirect_stderr(stderr):
                self.assertEqual(cli["topology"](12, report=True), (1, 12))
            self.assertIn("flat fallback", stderr.getvalue())
        with self.machine([0, 1, *range(8, 24)]):
            self.assertEqual(cli["topology"](16), (2, 8))

    def test_invalid_metadata(self):
        for key, value in [("index7/level", "2"), ("index7/type", "Data"),
                           ("index7/shared_cpu_list", "0-8"), ("index7/shared_cpu_list", "7-1"),
                           ("topology/thread_siblings_list", None), ("topology/thread_siblings_list", ""),
                           ("topology/thread_siblings_list", "1"), ("topology/thread_siblings_list", "0,8"),
                           ("topology/thread_siblings_list", "0,1")]:
            with self.subTest(key=key, value=value), self.machine(range(16), {(0, key): value}):
                self.assertEqual(cli["topology"](16), (1, 16))

    def test_generation_arguments_are_scoped(self):
        session = Mock()
        session.history.return_value = [{"success": True, "changed": False}]

        def passes(**options):
            session.reset_mock()
            with redirect_stdout(io.StringIO()):
                cli["generate"](session, "dut", {"sources": []}, "out", **options)
            return {call.args[0]: [arg for arg in call.kwargs["args"] if arg.startswith("-gen-")]
                    for call in session.run_pass.call_args_list}

        with patch.dict(os.environ, {"WOLVRIX_GRHSIM_WAVEFORM": "1", "WOLVRIX_GRHSIM_SNAPSHOT": "1",
                                     "GRHSIM_CACHE_GROUPS": "invalid"}):
            model = passes(generation={"waveform": "1", "snapshot": "1", "ingest-transaction-dir": "scratch"})
            self.assertEqual(session.read_sources.call_args.kwargs["generation_args"],
                             ["-gen-ingest-transaction-dir=scratch", "-gen-waveform=1"])
            self.assertEqual({name: args for name, args in model.items() if args}, {
                "hier-flatten": ["-gen-flatten-profile=0", "-gen-waveform=1"],
                "grhsim-partition-shape": ["-gen-waveform=1"],
                "grhsim-partition-skeleton": ["-gen-snapshot=1"],
            })
            observer = passes(reconstruct="bindings", generation={"nets": "dut.*", "history": "1"})
            self.assertEqual(session.read_sources.call_args.kwargs["generation_args"], ["-gen-nets=dut.*"])
            self.assertEqual(observer["hier-flatten"], ["-gen-flatten-profile=0", "-gen-nets=dut.*"])
            self.assertEqual(observer["grhsim-emit"], ["-gen-nets=dut.*", "-gen-history=1"])
            self.assertEqual([args for args in passes().values() if args], [["-gen-flatten-profile=0"]])
            self.assertEqual(session.read_sources.call_args.kwargs["generation_args"], [])

    def test_firrtl_model_and_observer_are_independent(self):
        request = {"sources": [{"language": "firrtl", "path": "dut.fir"}],
                   "firrtl_options": {"lower_threads": 4}}
        for options, compact, leaves in [
                ({}, True, True),
                ({"sim_threads": "1x1"}, True, True),
                ({"sim_threads": "1x8"}, True, False),
                ({"generation": {"bindings": "bindings"}}, True, False),
                ({"generation": {"waveform": "1"}}, True, False),
                ({"generation": {"snapshot": "1"}}, True, False),
                ({"generation": {"coverage": "branch"}}, True, True),
                ({"generation": {"nets": "*"}}, True, True),
                ({"backdoor": True}, True, False),
                ({"reconstruct": "bindings", "generation": {"nets": "*"}}, False, False),
                ({"logic_domain": "4state"}, False, False)]:
            with self.subTest(options=options), redirect_stdout(io.StringIO()):
                session = Mock()
                session.history.return_value = [{"success": True, "changed": False}]
                cli["generate"](session, "dut", request, "out", **options)
                inputs = session.read_sources.call_args.kwargs["firrtl_options"]
                self.assertEqual(inputs.get("node_annotations", True), not compact)
                self.assertEqual("-gen-ingest-prune-nodes=1" in session.read_sources.call_args.kwargs["generation_args"],
                                 compact and not options.get("generation") and not options.get("backdoor"))
                self.assertEqual(inputs["lower_threads"], 4)
                self.assertNotIn("node_annotations", request["firrtl_options"])
                calls = session.run_pass.call_args_list
                self.assertEqual(any("-compact-sparse" in call.kwargs["args"] for call in calls), compact)
                self.assertEqual(any("-simplify-leaves" in call.kwargs["args"] for call in calls), leaves)

    def test_four_state_mapping_options(self):
        for flags, generation, packed in [
                ([], {}, True), (["--no-packed-logic"], {}, False),
                (["--packed-logic"], {"snapshot": "1"}, False),
                (["--packed-logic"], {"waveform": "1"}, False)]:
            with self.subTest(flags=flags, generation=generation):
                args = cli["argument_parser"]().parse_args([
                    "--top-module", "dut", "--logic-domain", "4state", "--randomize-initial-x",
                    "--simplify-stats", "stats.json", *flags])
                session = Mock()
                session.history.return_value = [{"success": True, "changed": False}]
                with redirect_stdout(io.StringIO()):
                    cli["generate"](session, "dut", {"sources": []}, "out", generation=generation,
                                    logic_domain=args.logic_domain, randomize_initial_x=args.randomize_initial_x,
                                    packed_logic=args.packed_logic, simplify_stats=args.simplify_stats)
                calls = {call.args[0]: call.kwargs["args"] for call in session.run_pass.call_args_list}
                self.assertEqual("-packed-logic=1" in calls["grhsim-simplify-two-state-map"], packed)
                self.assertIn("-capacity=8" if packed else "-capacity=64", calls["grhsim-partition-cones"])
                self.assertIn("-model-output=stats.json", calls["grhsim-stats"])

    def test_generation_source(self):
        with self.machine(range(16)) as affinity:
            self.assertEqual(cli["topology"]("1x16"), (1, 16))
            affinity.assert_not_called()
            session = Mock()
            session.history.return_value = [{"success": True, "changed": False}]
            with redirect_stdout(io.StringIO()):
                cli["generate"](session, "dut", {"sources": []}, "out", sim_threads=16)
            affinity.assert_called_once_with(0)
            calls = {call.args[0]: call.kwargs["args"] for call in session.run_pass.call_args_list}
            for step in ("grhsim-partition-cones", "grhsim-partition-merge", "grhsim-emit"):
                self.assertIn("-cache-groups=2", calls[step])
                self.assertIn("-group-cores=8", calls[step])
            self.assertNotIn("grhsim-guide", calls)

    def test_multi_ccd_bilevel_defaults(self):
        for options, expect_bilevel in [
                ({"sim_threads": "4x8"}, True),
                ({"sim_threads": "8x8"}, True),
                ({"sim_threads": "12x8"}, True),
                ({"sim_threads": "2x8"}, False),
                ({"sim_threads": "4x8", "backdoor": True}, False),
                ({"sim_threads": "4x8", "logic_domain": "4state"}, False),
                ({"sim_threads": "4x8", "generation": {"snapshot": "1"}}, False),
                ({"sim_threads": "4x8", "generation": {"waveform": "1"}}, False)]:
            with self.subTest(options=options), redirect_stdout(io.StringIO()):
                session = Mock()
                session.history.return_value = [{"success": True, "changed": False}]
                cli["generate"](session, "dut", {"sources": []}, "out", **options)
                calls = {call.args[0]: call.kwargs["args"] for call in session.run_pass.call_args_list}
                self.assertEqual("grhsim-guide" in calls, expect_bilevel)
                self.assertEqual("-gen-hier-repcut=1" in calls["grhsim-partition-merge"], expect_bilevel)
                self.assertEqual("-gen-island-scenario-sched=1" in calls["grhsim-partition-merge"], expect_bilevel)

    def test_warmstart_reconvergent_writers(self):
        ws = runpy.run_path(str(Path(__file__).resolve().parents[1] / "bin/grhsim_evolution_cost.py"))
        # The same two first writers are reachable through 1 versus 2**depth paths.
        for depth in (1, 24):
            tasks = [{"island": 0, "task": 0}]
            join = 0
            for _ in range(depth):
                tasks.extend([{"island": 0, "task": join + 1, "preds": [join]},
                              {"island": 0, "task": join + 2, "preds": [join]},
                              {"island": 0, "task": join + 3, "preds": [join + 1, join + 2]}])
                join += 3
            tasks.extend([{"island": 0, "task": join + 1, "preds": [join], "written_states": ["a"]},
                          {"island": 0, "task": join + 2, "preds": [0], "written_states": ["b"],
                           "written_weights": [3]}])
            cal = {"tasks": [{"island": 0, "task": 0, "sampled_calls": 1, "compute_ticks": 100},
                             {"island": 0, "task": join, "sampled_calls": 1, "compute_ticks": 7}]}
            _, totals, ticks = ws["attribute_single_runtime"]({"islands": 1, "tasks": tasks}, cal)
            self.assertAlmostEqual(sum(ticks.values()), totals[0])
            self.assertAlmostEqual(ticks["a"], 25 + 7)
            self.assertAlmostEqual(ticks["b"], 75)

    # Automatic resolution must reject ambiguous names and incompatible shapes.
    def test_evolution_match(self):
        profile = runpy.run_path(str(Path(__file__).resolve().parents[1] / "bin/grhsim_evolution_match.py"))
        def reg(name, width=8, count=1):
            return (0, name, width, count, 1, int(count > 1))

        def one(src, dst, reason):
            mapping, report = profile["match"](src, dst)
            self.assertEqual(report["counts"][reason], len(src), report)
            return mapping

        src = [reg("core0.rob.head")]
        wrapped = [reg("wrapper$core0$rob$head")]
        self.assertEqual(one(src, wrapped, "suffix"), [(wrapped[0][1], 75)])
        one(wrapped, src, "suffix")
        one(src, src, "exact")
        one(src, [reg("core0.rob.head", 7)], "conflict")
        one([reg("arr", count=4)], [reg("arr", count=8)], "conflict")
        one(src, [(1, "core0.rob.head", 8, 1, 0, 0)], "unmatched")
        one(src, [reg("core1.rob.head")], "unmatched")
        one(src, [reg("core1.core0.rob.head")], "unmatched")
        one(src, wrapped + [reg("extra.core0.rob.head")], "ambiguous")
        one(wrapped + [reg("extra.core0.rob.head")], src, "ambiguous")
        short = [reg(f"unit.s{i}") for i in range(3)]
        longer = [reg("wrapper." + row[1]) for row in short]
        one(short, longer, "suffix")
        one(short[:2], longer[:2], "unmatched")
        one(short, longer + [reg("wrap." + row[1]) for row in short], "ambiguous")
        one([reg("core0.bank[2].port0")], [reg("core0.bank[3].port0")], "unmatched")

    def test_evolution_options(self):
        help_text = cli["argument_parser"]().format_help()
        self.assertIn("--collect-evolution-db", help_text)
        self.assertIn("--evolution-db PATH", help_text)
        for removed in ("--state-trace", "--host-uarch-db", "--design-profile", "--portable-scenarios",
                        "--evolution-audit", "--evolution-context", "--evolution-map"):
            self.assertNotIn(removed, help_text)


if __name__ == "__main__":
    unittest.main()
