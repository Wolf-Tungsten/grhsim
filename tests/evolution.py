"""Exercise the normal executable, directory aggregation and single-flag deployment."""
import json
from pathlib import Path
import shutil
import sqlite3
import subprocess
import sys
import tempfile
from contextlib import closing

driver, optimizer, binary = (Path(p).resolve() for p in sys.argv[1:])
source = Path(__file__).resolve().parents[1] / "example"


def run(*args, fail=False):
    result = subprocess.run(args, cwd=root, capture_output=True, text=True)
    assert (result.returncode != 0) == fail, (args, result.stdout, result.stderr)
    assert "Traceback" not in result.stderr
    return result.stderr if fail else result.stdout


with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    help_text = run(driver, "--help")
    assert "weights " not in help_text and "--collect-evolution-db" in help_text
    assert "--collect-design-profile" not in help_text
    for arg in ("--collect-design-profile", "--collect-opt-design-profile", "--collect-evolution-db=dest",
                "--host-uarch-db", "--design-profile-db", "--design-profile-audit", "--design-profile-map",
                "--design-history-context", "--state-trace", "--emit-state-trace", "--export-host-features"):
        run(driver, "--top-module", "Accumulator", arg, source / "Accumulator.fir", fail=True)
    for command in ("audit", "host", "train", "import"):
        run(optimizer, command, "--db", "anything", fail=True)
    run(driver, "weights", "inspect", fail=True)
    path = root / "nightly build"
    path.mkdir()
    emu = path / "emu"
    shutil.copy2(binary, emu)
    (root / "linked-emu").symlink_to(emu)
    run(root / "linked-emu")
    suffix = ".grhsim.evolution.slice.db"
    assert not list(root.glob("*" + suffix))
    profiles = sorted(path.glob("*" + suffix))
    assert len(profiles) == 2 and len(list(path.iterdir())) == 3
    other = root / "another"
    other.mkdir()
    seen = set()
    for profile in profiles:
        info = json.loads(run(optimizer, "inspect", profile))
        assert info["kind"] == "evolution-slice" and info["has_timing"]
        assert info["host_cpu"]
        phases = info["sampling"]["sampled_evals"]
        seen.add(phases)
        with closing(sqlite3.connect(profile)) as db:
            assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
            assert db.execute("SELECT sampled_evals FROM overview").fetchone() == (phases,)
            assert db.execute("SELECT calls FROM task_cost").fetchone() == (phases // 2,)
            assert db.execute("SELECT toggle_evals FROM state_activity").fetchone() == (phases // 2 - 1,)
            assert list(db.execute("SELECT start_eval,evals FROM replay_window ORDER BY seq")) == [
                (i, min(64, phases - i)) for i in range(0, phases, 64)]
    assert seen == {64, 4098}
    moved = Path(shutil.move(profiles[0], other))
    empty = root / "empty"
    empty.mkdir()
    assert "no completed" in run(optimizer, empty, fail=True)
    result = json.loads(run(optimizer, path, other, path, empty))
    assert result["captures"] == 2 and result["observations"] == 2
    db = root / "Accumulator.grhsim.evolution.db"
    with closing(sqlite3.connect(db)) as conn:
        assert sorted(conn.execute("SELECT valid,toggle FROM stat")) == [(64, 31), (4098, 2048)]
        assert conn.execute("SELECT captures,fitted_states FROM overview").fetchone() == (2, 1)
        assert conn.execute("SELECT activity_revisions,timing_revisions,source_revisions,timing_observations "
                            "FROM overview").fetchone() == (1, 1, 1, 2)
        assert conn.execute("SELECT name,work_percent FROM state_cost").fetchone() == ("value", 100.)
        assert conn.execute("SELECT hosts FROM overview").fetchone() == (1,)
        assert conn.execute("SELECT count(*) FROM provenance").fetchone() == (2,)
        assert conn.execute("SELECT count(*) FROM timing_sources").fetchone() == (2,)
        assert conn.execute("SELECT sampled_evals FROM state_summary").fetchone() == (4162,)
        assert conn.execute("SELECT count(*) FROM capture_summary").fetchone() == (2,)
    info = json.loads(run(optimizer, "inspect", db))
    assert sorted((r["phases"], r["windows"]) for r in info["captures"]) == [(64, 1), (4098, 16)]
    assert info["state_work"]["states"] == 1
    assert "overwrite" in run(optimizer, path, other, fail=True)
    repeat = json.loads(run(optimizer, profiles[1], moved, "-o", "copy.grhsim.evolution.db"))
    assert result["content_id"] == repeat["content_id"]
    args = (driver, "--cc", "--incr", "--threads", "4x2", "--Mdir", "delivery",
            "--top-module", "Accumulator", "--evolution-db", db,
            source / "Accumulator.fir", source / "Adder.sv")
    assert "projected 1" in run(*args)
    assert "incremental hit" in run(*args)
    damaged = root / "damaged.grhsim.evolution.db"
    shutil.copy2(db, damaged)
    with closing(sqlite3.connect(damaged)) as conn, conn:
        conn.execute("UPDATE stat SET toggle=toggle+1")
    assert "corrupt Evolution capture" in run(*args[:-3], damaged, *args[-2:], fail=True)
    assert "corrupt Evolution capture" in run(optimizer, "inspect", damaged, fail=True)
    assert "combine slices" in run(*args[:-3], moved, *args[-2:], fail=True)
    report = run(optimizer, "inspect", "--summary", db)
    assert "Captures            2" in report and "Timing records      2" in report
    assert "Task timing" in run(optimizer, "inspect", "--summary", moved)
    assert "must end" in run(optimizer, path, "-o", "wrong.db", fail=True)
    model = json.loads((root / "delivery/manifest.json").read_text())
    assert model["evolution_db"] == result["content_id"] and not model.get("collect_evolution_db")
    prefix = "+grhsim-evolution-"
    custom = root / "custom path" / ("selected" + suffix)
    output = prefix + "output=" + str(custom)
    run(emu, "--", output, prefix + "start=10", prefix + "length=22",
        prefix + "window=4", prefix + "stride=10")
    with closing(sqlite3.connect(custom)) as conn:
        assert conn.execute("SELECT * FROM sampling").fetchone() == (10, 22, 4, 10, 32, 10)
        assert list(conn.execute("SELECT start_eval,evals FROM replay_window")) == [(10, 4), (20, 4), (30, 2)]
        assert conn.execute("SELECT toggle_evals FROM state_activity").fetchone() == (5,)
        assert conn.execute("SELECT calls FROM task_cost").fetchone() == (5,)
    run(optimizer, custom, "-o", "custom.grhsim.evolution.db")
    gap = root / ("gap" + suffix)
    run(emu, prefix + "output=" + str(gap), prefix + "length=4064",
        prefix + "window=64", prefix + "stride=2000")
    with closing(sqlite3.connect(gap)) as conn:
        assert conn.execute("SELECT * FROM sampling").fetchone() == (0, 4064, 64, 2000, 4064, 192)
        # Two gaps of 1808 evals, one invocation per clock, every 16th invocation timed.
        assert conn.execute("SELECT DISTINCT calls FROM task_cost").fetchall() == [(113,)]
        assert conn.execute("SELECT toggle_evals FROM state_activity").fetchone() == (95,)
    policy = json.loads(run(optimizer, "inspect", gap))
    assert policy["timing_gap_warmup_evals"] == 128 and policy["timing_stride_calls"] == 16
    assert "one in 16 calls" in run(optimizer, "inspect", "--summary", gap)
    assert "overwrite" in run(emu, output, fail=True)
    run(emu, "--forward", prefix + "length=13", fail=True)
    run(emu, output, prefix + "dir=here", fail=True)
    run(emu, prefix + "output=bad.db", fail=True)
    run(emu, prefix + "disable")
    parallel = [subprocess.Popen([emu, prefix + "dir=shared", prefix + "stride=2",
                                  prefix + "length=8"], cwd=root) for _ in range(3)]
    assert [process.wait() for process in parallel] == [0, 0, 0]
    group = list((root / "shared").glob("*" + suffix))
    assert len(group) == len(list((root / "shared").iterdir())) == 3
    for item in group:
        sample = json.loads(run(optimizer, "inspect", item))
        assert sample["sampling"]["sampled_evals"] == 4 and not sample["has_timing"]
    assert json.loads(run(optimizer, "shared", "-o", "shared.grhsim.evolution.db"))["captures"] == 1
    with closing(sqlite3.connect(group[0])) as conn, conn:
        conn.execute("DELETE FROM stat")
    assert "state counters" in run(optimizer, "inspect", group[0], fail=True)
    run(emu, prefix + "start=9000")
    assert len(list(path.iterdir())) == 2
    run(emu, "--forward", prefix + "dir=forward")
    forwarded, = (root / "forward").glob("*" + suffix)
    assert json.loads(run(optimizer, "inspect", forwarded))["sampling"]["sampled_evals"] == 12
    for bad in ("window=0", "window=65", "start=-2", "length=xx", "stride=0", "oops=2"):
        run(emu, prefix + bad, fail=True)
    run(emu, prefix + "stride=2", prefix + "window=3", fail=True)
    with closing(sqlite3.connect(moved)) as conn, conn:
        original = conn.execute("SELECT metadata FROM manifest").fetchone()[0]
        conn.execute("UPDATE manifest SET target='Other',metadata=?",
                     (json.dumps(dict(json.loads(original), top="Other")),))
    assert "cannot combine" in run(optimizer, path, moved, "-o", "bad.grhsim.evolution.db", fail=True)
    with closing(sqlite3.connect(moved)) as conn, conn:
        conn.execute("UPDATE manifest SET target='Accumulator',metadata=?", (original,))
        conn.execute("DELETE FROM replay_window WHERE seq=0")
    run(optimizer, moved, "-o", "bad.grhsim.evolution.db", fail=True)
    assert not (root / "bad.grhsim.evolution.db").exists()
    print("Evolution slices, sampling controls, SQLite views, aggregation and deployment passed")
