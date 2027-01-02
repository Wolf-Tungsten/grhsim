"""Evolution collection metadata, slice discovery and cost fitting."""
from contextlib import closing, contextmanager
import hashlib
import json
import math
import os
from pathlib import Path
import re
import sqlite3
import struct
import subprocess


def sha(data):
    return hashlib.sha256(data).hexdigest()


def check_digest(value, size=64):
    if not isinstance(value, str) or not re.fullmatch(f"[0-9a-f]{{{size}}}", value):
        raise ValueError("invalid history digest")
    return value


def fingerprints(path):
    """Stream raw, locator-free and logic-only FIRRTL fingerprints in one pass."""
    raw = hashlib.sha256()
    rtl = hashlib.sha256()
    modules = []
    module = None
    started = False
    header = re.compile(rb"^  (?:public |private )?(?:ext|int)?module\s+(\S+?)(?:\s|:)")
    with Path(path).open("rb") as stream:
        for line in stream:
            raw.update(line)
            if not started:
                if not line.startswith((b"  module ", b"  public module ", b"  extmodule ")):
                    continue
                started = True
            pos = line.find(b" @[", line.rfind(b'"') + 1)
            if pos >= 0:
                line = line[:pos] + (b"\n" if line.endswith(b"\n") else b"")
            rtl.update(line)
            if not line.startswith(b"    "):
                match = header.match(line)
                if match:
                    module = None
                    if match[1] != b"CommitIDModule":
                        module = hashlib.sha256()
                        modules.append(module)
            if module is not None:
                # Keep the order of statements within a module. Ignore formatting,
                # comments, module order and the generated XiangShan revision stamp.
                body = line[line.rfind(b'"') + 1:]
                if b";" in body:
                    line = line[:len(line) - len(body) + body.index(b";")]
                tokens = line.split()
                if tokens:
                    module.update(b" ".join(tokens) + b"\n")
    if not modules:
        raise ValueError(f"no usable FIRRTL modules in {path}")
    return dict(raw=raw.hexdigest(), rtl=rtl.hexdigest(),
                logic=sha(b"".join(sorted(m.digest() for m in modules))))


def file_sha(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def head(repository):
    return check_digest(subprocess.check_output(
        ["git", "-C", repository, "rev-parse", "HEAD"], text=True, timeout=10).strip(), 40)


def collection_metadata(top, sources):
    fir = [Path(s["path"]) for s in sources if s["language"] == "firrtl"]
    primary = fir[0] if fir else Path(sources[0]["path"])
    try:
        revision = check_digest(subprocess.check_output(
            ["git", "-C", primary.parent, "rev-parse", "HEAD"], stderr=subprocess.DEVNULL,
            text=True, timeout=10).strip(), 40)
    except (OSError, subprocess.SubprocessError, ValueError):
        revision = None
    fp = None
    if len(fir) == 1:
        try:
            fp = fingerprints(primary)
        except ValueError:
            # Ordinary collection also supports non-Chisel module layouts.
            pass
    inputs = [fp["raw"] if fp and s["language"] == "firrtl" else file_sha(Path(s["path"]))
              for s in sources]
    identity = sha("".join(inputs).encode())
    return dict(schema="grhsim-evolution-v1", top=top, revision=revision, inputs=identity, firrtl=fp)


SLICE_SUFFIX = ".grhsim.evolution.slice.db"


def find_slices(roots):
    found = set()

    def fail(error):
        raise error

    for root in roots:
        if root.is_file() and root.name.endswith(SLICE_SUFFIX):
            found.add(root.resolve())
            continue
        if not root.is_dir():
            raise ValueError(f"expected a directory or *{SLICE_SUFFIX}: {root}")
        for path, dirs, files in os.walk(root.resolve(), onerror=fail):
            dirs[:] = [d for d in dirs if d != ".git" and not d.startswith(".grhsim-evolution-")]
            found.update((Path(path) / name).resolve() for name in files if name.endswith(SLICE_SUFFIX))
    if not found:
        raise ValueError("no completed slices found, run an executable built with --collect-evolution-db")
    return sorted(found)


@contextmanager
def open_slice(path):
    try:
        with closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)) as db:
            db.execute("PRAGMA trusted_schema=OFF")
            db.execute("BEGIN")
            (kind, version, top, metadata, cpu), = db.execute("SELECT kind,version,target,metadata,host_cpu FROM manifest")
            record = json.loads(metadata)
            record["host_cpu"] = cpu
            if (kind != "evolution-slice" or version != 1 or top != record["top"]
                    or record["schema"] != "grhsim-evolution-v1" or type(record["timing"]) is not bool
                    or not re.fullmatch(r"[a-zA-Z_][a-zA-Z0-9_]*", top)):
                raise ValueError("invalid slice manifest")
            sample, = db.execute("SELECT start_eval,length_evals,window_evals,stride_evals,"
                                 "end_eval_exclusive,sampled_evals FROM sampling")
            start, length, window, stride, end, phases = sample
            if (not all(type(v) is int for v in sample) or not 0 <= start < end or length < 0
                    or not 1 <= window <= 64 or not window <= stride <= 0xffffffff
                    or (length and end - start > length) or not 1 <= phases <= 0xffffffff):
                raise ValueError("invalid sampling range")
            blocks = (end - start + stride - 1) // stride
            total = 0
            for i, first, count, size in db.execute(
                    "SELECT seq,start_eval,evals,length(payload) FROM replay_window ORDER BY seq"):
                if (i * window != total or first != start + i * stride or first >= end
                        or count != min(window, end - first) or size < 28 + 16 * count):
                    raise ValueError("inconsistent replay window")
                total += count
            if total != phases or total != (blocks - 1) * window + min(window, end - start - (blocks - 1) * stride):
                raise ValueError("incomplete slice")
            attachments = [name for name, in db.execute("SELECT name FROM attachment ORDER BY name")]
            if (attachments not in (["assignment", "dag"], ["assignment", "dag", "timing"])
                    if record["timing"] else bool(attachments)):
                raise ValueError("inconsistent slice attachments")
            if db.execute("""SELECT 1 FROM symbol s LEFT JOIN stat t USING(idx)
                             WHERE s.kind NOT IN ('input','state') OR s.kind IS NULL
                                OR (s.kind='state') != (t.idx IS NOT NULL) LIMIT 1""").fetchone():
                raise ValueError("inconsistent slice state counters")
            yield db, record, sample, blocks
    except (sqlite3.Error, ValueError, KeyError, TypeError, AttributeError, OverflowError, struct.error) as exc:
        raise ValueError(f"{path}: {exc}") from exc


def normalized(values):
    total = sum(values)
    if not math.isfinite(total) or total <= 0 or any(x < 0 or not math.isfinite(x) for x in values):
        raise ValueError("invalid historical work")
    return [v / total for v in values]


def fit(samples):
    # The starting estimate conserves the work of each historical run.
    # Correct systematic skew using only that run's own partition totals.
    basis = [sum(col) / len(samples) for col in zip(*(s[2] for s in samples))]
    x = basis
    for _ in range(40):
        updates = [0.] * len(x)
        for groups, goal, _ in samples:
            estimated = normalized([sum(x[i] for i in group) for group in groups])
            for group, wanted, got in zip(groups, goal, estimated):
                if not got:
                    continue
                delta = math.log(max(.4, min(2.5, wanted / got))) / len(samples)
                for i in group:
                    updates[i] += delta
        x = normalized([max(b * .25, min(b * 4, a * math.exp(d))) for a, b, d in zip(x, basis, updates)])
    return x


def access_rows(dag, timing, names, prior):
    """Build sparse features in the same order as the DAG writer."""
    ticks, calls = {}, {}
    for row in timing["tasks"]:
        key = row["island"], row["task"]
        ticks[key] = ticks.get(key, 0) + row["compute_ticks"]
        calls[key] = calls.get(key, 0) + row["sampled_calls"]
    for task in dag["tasks"]:
        key = task["island"], task["task"]
        written = task.get("written_states", [])
        if written:
            weights = task.get("written_weights", [1] * len(written))
            if len(weights) != len(written) or any(not 1 <= w <= 2**53 for w in weights):
                raise ValueError("invalid writer weights")
            row = [(names[s] * 2 + 1, prior[s] * math.sqrt(w))
                   for s, w in zip(written, weights) if s in names]
        else:
            row = [(names[s] * 2, prior[s]) for s in task.get("read_states", []) if s in names]
        if row:
            length = math.sqrt(sum(x * x for _, x in row))
            yield [(j, x / length) for j, x in row], math.sqrt(ticks[key] / calls[key])


def fit_access(rows, size):
    # Nonnegative ridge regression of sqrt(mean task ticks). Each state
    # has separate coefficients for readers and writers. Keep the sparse
    # rows offline and discard the historical task indices on publication.
    target = [0.] * size
    scale = [.05] * size
    for row, y in rows:
        for j, x in row:
            target[j] += x * y
            scale[j] += x
    beta = [a / b for a, b in zip(target, scale)]
    for _ in range(12):
        denom = [.05 * b for b in beta]
        for row, _ in rows:
            predicted = sum(x * beta[j] for j, x in row)
            for j, x in row:
                denom[j] += x * predicted
        beta = [b * a / (d + 1e-8) for a, b, d in zip(target, beta, denom)]
    return beta


def train(observations, live, attribute):
    names = {s: i for i, s in enumerate(live)}
    prior = {s: math.sqrt(v + .005) for s, v in live.items()}
    samples = []
    accesses = []
    for obs in observations:
        def load(field):
            return obs[field].read_bytes()
        dag = json.loads(load("dag"))
        timing = json.loads(load("timing"))
        if (dag["schema"] != "grhsim-warmstart-dag-v1" or timing["schema"] != "grhsim-task-cal-v1"
                or dag["mode"] != timing["mode"] or dag["islands"] != timing["logical_islands"]
                or dag["lanes_per_island"] != timing["island_lanes"]):
            raise ValueError("incompatible historical DAG and timing")
        tasks = {(t["island"], t["task"]) for t in dag["tasks"]}
        if (not tasks or len(tasks) != len(dag["tasks"])
                or any(not 0 <= i < dag["islands"] for i, _ in tasks)
                or tasks != {(t["island"], t["task"]) for t in timing["tasks"]}):
            raise ValueError("mismatched historical task coverage")
        for row in timing["tasks"]:
            if (not math.isfinite(row["compute_ticks"]) or row["compute_ticks"] < 0
                    or not math.isfinite(row["sampled_calls"]) or row["sampled_calls"] <= 0):
                raise ValueError("invalid historical timing")
        p1, body, states = attribute(dag, timing, prior)
        accesses.extend(access_rows(dag, timing, names, prior))
        groups = [[] for _ in p1]
        lines = load("assignment").decode().splitlines()
        if lines[:2] != ["#GrhIslandAssign01", f"#islands {len(groups)}"]:
            raise ValueError("incompatible historical assignment")
        visited = set()
        for line in lines[2:]:
            name, owner = line.split("\t")
            if name in names:
                if name in visited or not 0 <= int(owner) < len(groups):
                    raise ValueError("invalid historical state owner")
                groups[int(owner)].append(names[name])
                visited.add(name)
        if len(visited) < .9 * len(names):
            raise ValueError("insufficient common states to fit historical work")
        fixed = .27 * sum(p1) / len(p1)
        adjusted = normalized([max(.1 * a, a - fixed) for a in p1])
        goal = [.55 * a + .45 * b for a, b in zip(normalized(body), adjusted)]
        samples.append((groups, goal, normalized([states.get(s, 0.) for s in live])))
    if not samples:
        raise ValueError("empty history")
    beta = fit_access(accesses, len(names) * 2)
    work = [(s, round(v * 1e6, 4), round(prior[s], 8), round(beta[2*i], 8), round(beta[2*i+1], 8))
            for i, (s, v) in enumerate(zip(live, fit(samples))) if round(v * 1e6, 4) > 0]
    return work
