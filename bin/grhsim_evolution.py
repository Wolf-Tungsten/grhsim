"""Collect and apply GRHSIM Evolution databases."""
import argparse
from collections import namedtuple
from contextlib import closing, contextmanager
import hashlib
import json
import math
import os
from pathlib import Path
import sqlite3
import struct
import sys
import tempfile

HERE = Path(__file__).resolve().parent
SUFFIX = ".grhsim.evolution.db"
Observations = namedtuple("Observations", "dictionary_id dictionary stats windows")


def history_module():
    if __package__:
        from . import grhsim_evolution_history
        return grhsim_evolution_history
    import runpy
    from types import SimpleNamespace
    return SimpleNamespace(**runpy.run_path(str(HERE / "grhsim_evolution_history.py")))


def matcher_module():
    if __package__:
        from . import grhsim_evolution_match
        return grhsim_evolution_match
    import runpy
    from types import SimpleNamespace
    return SimpleNamespace(**runpy.run_path(str(HERE / "grhsim_evolution_match.py")))


def hash_rows(rows):
    digest = hashlib.sha256()
    for row in rows:
        digest.update(json.dumps(row, separators=(",", ":"), allow_nan=False).encode())
        digest.update(b"\n")
    return digest.hexdigest()


def validate_window(data, start, length, inputs, shape):
    """Check sparse input and state indices before the guide can replay a window."""
    if struct.unpack_from("<QQQ", data) != (start, length, 0) or not 1 <= length <= 64:
        raise ValueError("invalid Evolution window")
    pos = 24

    def take(fmt):
        nonlocal pos
        values = struct.unpack_from(fmt, data, pos)
        pos += struct.calcsize(fmt)
        return values

    def changes():
        nonlocal pos
        for _ in range(take("<I")[0]):
            field, leaf, size = take("<III")
            if field >= len(shape) or leaf >= shape[field][0] or not 0 < size <= shape[field][1]:
                raise ValueError("invalid Evolution state change")
            pos += size

    changes()
    for i in range(length):
        if take("<Q")[0] != start + i:
            raise ValueError("inconsistent Evolution eval index")
        for _ in range(take("<I")[0]):
            if take("<IQ")[0] >= inputs:
                raise ValueError("invalid Evolution input index")
        changes()
    if pos != len(data):
        raise ValueError("invalid Evolution window length")


def extract(db, sample, blocks):
    symbols, counters, shape = [], [], []
    inputs = 0
    rows = db.execute("""SELECT s.idx,s.kind,s.name,s.width_bits,s.leaves,s.leaf_bytes,s.is_array,
                                t.mode,t.valid,t.toggle,t.nz FROM symbol s LEFT JOIN stat t USING(idx)
                         ORDER BY s.idx""")
    for index, row in enumerate(rows):
        idx, kind, name, width, leaves, size, array, mode, valid, toggle, nz = row
        if (idx != index or not isinstance(name, str) or not name or len(name.encode()) > 65536
                or not all(type(n) is int for n in (width, leaves, size, array))
                or not 1 <= width <= 0xffffffff or not 1 <= leaves <= 0xffffffff or array not in (0, 1)):
            raise ValueError("invalid slice symbol")
        pi = int(kind == "input")
        if pi:
            if shape or (leaves, size, array) != (1, 0, 0):
                raise ValueError("invalid input shape or order")
            inputs += 1
        else:
            expected = "window" if not array or leaves * size <= 4096 else "hash" if leaves * size <= 65536 else "missing"
            if (not 1 <= size <= 256 or mode != expected or valid != (0 if mode == "missing" else sample[-1])
                    or not all(type(v) is int for v in (valid, toggle, nz))
                    or not 0 <= toggle <= valid or not 0 <= nz <= valid):
                raise ValueError(f"invalid state activity for {name}")
            shape.append((leaves, size))
            counters.append((idx, mode, valid, toggle, nz))
        symbols.append((pi, name, width, leaves, size, array))
    if inputs > 1_000_000 or len(shape) > 10_000_000 or not symbols:
        raise ValueError("invalid symbol counts")
    windows = []
    remaining = 1 << 30
    count = min(blocks, 16)
    for i in range(count):
        seq = i * (blocks - 1) // max(1, count - 1)
        row = db.execute("SELECT start_eval,evals,payload FROM replay_window WHERE seq=? AND length(payload)<=?",
                         (seq, remaining)).fetchone()
        if not row:
            raise ValueError("missing window or replay data exceeds 1 GiB")
        start, length, data = row
        validate_window(data, start, length, inputs, shape)
        remaining -= len(data)
        windows.append((seq, start, length, data))
    return symbols, counters, windows


def capture_id(dictionary, counters, windows, sample):
    hashes = [(seq, start, length, hashlib.sha256(data).hexdigest()) for seq, start, length, data in windows]
    return hash_rows([dictionary, hash_rows(counters), hashes, sample])


def schema(db):
    db.executescript("""
        CREATE TABLE manifest(kind TEXT,version INTEGER,target TEXT,content_id TEXT);
        CREATE TABLE source(revision TEXT,inputs TEXT,raw TEXT,rtl TEXT,logic TEXT,
                            PRIMARY KEY(revision,inputs));
        CREATE TABLE provenance(capture_sha256 TEXT,revision TEXT,inputs TEXT,host_cpu TEXT,timing_sha256 TEXT,
                                PRIMARY KEY(capture_sha256,revision,inputs,host_cpu,timing_sha256)) WITHOUT ROWID;
        CREATE TABLE symbol(dictionary TEXT,idx INTEGER,input INTEGER,name TEXT,width INTEGER,
                            leaves INTEGER,stride INTEGER,is_array INTEGER,PRIMARY KEY(dictionary,idx)) WITHOUT ROWID;
        CREATE TABLE capture(id INTEGER PRIMARY KEY,sha256 TEXT UNIQUE,revision TEXT,dictionary TEXT,
            start_eval INTEGER,length_evals INTEGER,window_evals INTEGER,stride_evals INTEGER,
            end_eval_exclusive INTEGER,sampled_evals INTEGER);
        CREATE TABLE stat(capture INTEGER,idx INTEGER,mode TEXT,valid INTEGER,toggle INTEGER,nz INTEGER,
                          PRIMARY KEY(capture,idx)) WITHOUT ROWID;
        CREATE TABLE window(sha256 TEXT,seq INTEGER,start_eval INTEGER,evals INTEGER,payload BLOB,
                            PRIMARY KEY(sha256,seq));
        CREATE TABLE timing_sources(revision TEXT,rtl_sha256 TEXT,timing_sha256 TEXT PRIMARY KEY,
                                    dag_sha256 TEXT,assignment_sha256 TEXT);
        CREATE TABLE state_work(name TEXT PRIMARY KEY,mass REAL,prior REAL,reader REAL,writer REAL) WITHOUT ROWID;
        CREATE VIEW state_activity AS
          SELECT c.id AS capture_id,c.revision,s.name,s.width AS width_bits,s.leaves,
                 t.mode,t.valid AS sampled_evals,t.toggle AS toggle_evals,t.nz AS nonzero_evals,
                 1.0*t.toggle/nullif(t.valid,0) AS toggle_rate,1.0*t.nz/nullif(t.valid,0) AS nonzero_rate
          FROM capture c JOIN stat t ON t.capture=c.id
          JOIN symbol s ON s.dictionary=c.dictionary AND s.idx=t.idx;
        CREATE VIEW capture_summary AS
          SELECT c.id AS capture_id,c.revision,c.start_eval,c.end_eval_exclusive,c.window_evals,c.stride_evals,
                 c.sampled_evals,(SELECT count(*) FROM stat WHERE capture=c.id) AS states,
                 (SELECT count(*) FROM window w WHERE w.sha256=c.sha256) AS replay_windows,
                 c.sha256 AS capture_sha256 FROM capture c;
        CREATE VIEW state_summary AS
          SELECT name,width_bits,leaves,count(*) AS captures,sum(sampled_evals) AS sampled_evals,
                 1.0*sum(toggle_evals)/nullif(sum(sampled_evals),0) AS toggle_rate,
                 1.0*sum(nonzero_evals)/nullif(sum(sampled_evals),0) AS nonzero_rate
          FROM state_activity GROUP BY name,width_bits,leaves;
        CREATE VIEW state_cost AS
          SELECT name,mass AS work_ppm,100.0*mass/sum(mass) OVER () AS work_percent,
                 prior,reader AS read_coefficient,writer AS write_coefficient FROM state_work;
        CREATE VIEW overview AS
          SELECT kind,version,target,content_id,(SELECT count(*) FROM capture) AS captures,
                 (SELECT count(DISTINCT revision) FROM provenance) AS activity_revisions,
                 (SELECT count(*) FROM window) AS replay_windows,
                 (SELECT count(*) FROM state_work) AS fitted_states,
                 (SELECT count(*) FROM timing_sources) AS timing_observations,
                 (SELECT count(DISTINCT revision) FROM timing_sources) AS timing_revisions,
                 (SELECT count(DISTINCT revision) FROM provenance) AS source_revisions,
                 (SELECT count(DISTINCT host_cpu) FROM provenance) AS hosts FROM manifest;
    """)


def content_id(db, top):
    return hash_rows(["evolution", 1, top,
                      hash_rows(db.execute("SELECT * FROM source ORDER BY revision,inputs")),
                      hash_rows(db.execute("SELECT * FROM provenance ORDER BY 1,2,3,4,5")),
                      hash_rows(db.execute("SELECT sha256,revision FROM capture ORDER BY sha256")),
                      hash_rows(db.execute("SELECT * FROM timing_sources ORDER BY timing_sha256")),
                      hash_rows(db.execute("SELECT * FROM state_work ORDER BY name"))])


def fit(db, observations):
    if __package__:
        from .grhsim_evolution_cost import attribute_single_runtime
    else:
        import runpy
        attribute_single_runtime = runpy.run_path(str(HERE / "grhsim_evolution_cost.py"))["attribute_single_runtime"]
    live = {}
    for name, width, leaves, rate, nz in db.execute(
            "SELECT name,width_bits,leaves,toggle_rate,nonzero_rate FROM state_summary ORDER BY name,width_bits,leaves"):
        if rate is not None:
            scale = 1 + .15 * math.log2(max(1, width * min(64, leaves)))
            live[name] = scale * (rate + (.002 if nz else 0))
    if not live:
        return
    values = history_module().train(observations, live, attribute_single_runtime)
    db.executemany("INSERT INTO state_work VALUES(?,?,?,?,?)", values)


def aggregate(paths, output):
    history = history_module()
    if output is None:
        with history.open_slice(paths[0]) as (_, record, _, _):
            output = Path(record["top"] + SUFFIX)
    if not output.name.endswith(SUFFIX):
        raise ValueError(f"aggregate output must end in {SUFFIX}")
    if output.exists():
        raise ValueError(f"refusing to overwrite {output}")
    top, seen, dictionaries, timings = None, {}, set(), {}
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        root = Path(tmp)
        built = root / "aggregate.db"
        with closing(sqlite3.connect(built)) as db, db:
            schema(db)
            for path in paths:
                with history.open_slice(path) as (src, record, sample, blocks):
                    top = top or record["top"]
                    if top != record["top"]:
                        raise ValueError(f"cannot combine top {top} with {record['top']}")
                    identity = history.check_digest(record["inputs"])
                    revision = history.check_digest(record["revision"], 40) if record["revision"] else None
                    fp = record["firrtl"]
                    hashes = [history.check_digest(fp[k]) for k in ("raw", "rtl", "logic")] if fp else [None]*3
                    source = (revision or "", identity, *hashes)
                    db.execute("INSERT OR IGNORE INTO source VALUES(?,?,?,?,?)", source)
                    if db.execute("SELECT * FROM source WHERE revision=? AND inputs=?", source[:2]).fetchone() != source:
                        raise ValueError("conflicting source fingerprints")
                    rev = revision or identity
                    symbols, counters, windows = extract(src, sample, blocks)
                    dictionary = hash_rows(symbols)
                    key = capture_id(dictionary, counters, windows, sample)
                    if dictionary not in dictionaries:
                        db.executemany("INSERT INTO symbol VALUES(?,?,?,?,?,?,?,?)",
                                       ((dictionary, i, *r) for i, r in enumerate(symbols)))
                        dictionaries.add(dictionary)
                    if key not in seen:
                        seen[key] = len(seen) + 1
                        cid = seen[key]
                        db.execute("INSERT INTO capture VALUES(?,?,?,?,?,?,?,?,?,?)", (cid, key, rev, dictionary, *sample))
                        db.executemany("INSERT INTO stat VALUES(?,?,?,?,?,?)", ((cid, *row) for row in counters))
                        db.executemany("INSERT INTO window VALUES(?,?,?,?,?)", ((key, *row) for row in windows))
                    else:
                        db.execute("UPDATE capture SET revision=min(revision,?) WHERE sha256=?", (rev, key))
                    origin = (key, rev, identity, record["host_cpu"])
                    if not src.execute("SELECT 1 FROM attachment WHERE name='timing'").fetchone():
                        db.execute("INSERT OR IGNORE INTO provenance VALUES(?,?,?,?,'')", origin)
                        continue
                    files = {}
                    for name, content in src.execute("SELECT name,content FROM attachment"):
                        data = content.encode()
                        file = root / history.sha(data)
                        if not file.exists():
                            file.write_bytes(data)
                        files[name] = file
                    digest = files["timing"].name
                    db.execute("INSERT OR IGNORE INTO provenance VALUES(?,?,?,?,?)", (*origin, digest))
                    if digest in timings and timings[digest] != files:
                        raise ValueError("conflicting task timing attribution")
                    timings[digest] = files
                    db.execute("INSERT OR IGNORE INTO timing_sources VALUES(?,?,?,?,?)",
                               (rev, hashes[1], digest, files["dag"].name, files["assignment"].name))
                    if db.execute("SELECT revision,rtl_sha256 FROM timing_sources WHERE timing_sha256=?",
                                  (digest,)).fetchone() != (rev, hashes[1]):
                        raise ValueError("conflicting timing source")
            if timings:
                fit(db, [timings[k] for k in sorted(timings)])
            checksum = content_id(db, top)
            db.execute("INSERT INTO manifest VALUES('evolution',1,?,?)", (top, checksum))
        os.link(built, output)
    return dict(target=top, content_id=checksum, captures=len(seen), observations=len(timings), output=str(output))


@contextmanager
def snapshot(path):
    if path.name.endswith(".grhsim.evolution.slice.db"):
        raise ValueError("combine slices with grhsim-evolution before using --evolution-db")
    try:
        with closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)) as db:
            db.execute("PRAGMA trusted_schema=OFF")
            db.execute("BEGIN")
            (kind, version, top, checksum), = db.execute("SELECT * FROM manifest")
            if kind != "evolution" or version != 1:
                raise ValueError("expected an Evolution database")
            rows = list(db.execute("SELECT sha256,revision FROM capture ORDER BY sha256"))
            if not rows or checksum != content_id(db, top):
                raise ValueError("empty or corrupt Evolution database")
            yield db, top, checksum, rows
    except (sqlite3.Error, TypeError, ValueError, struct.error, IndexError, KeyError, OverflowError) as exc:
        raise ValueError(f"{path}: {exc}") from exc


def capture(db, key):
    cid, dictionary, *sample = db.execute(
        "SELECT id,dictionary,start_eval,length_evals,window_evals,stride_evals,end_eval_exclusive,sampled_evals "
        "FROM capture WHERE sha256=?", (key,)).fetchone()
    symbols = list(db.execute("SELECT input,name,width,leaves,stride,is_array FROM symbol WHERE dictionary=? ORDER BY idx",
                              (dictionary,)))
    counters = list(db.execute("SELECT idx,mode,valid,toggle,nz FROM stat WHERE capture=? ORDER BY idx", (cid,)))
    windows = list(db.execute("SELECT seq,start_eval,evals,payload FROM window WHERE sha256=? ORDER BY seq", (key,)))
    if dictionary != hash_rows(symbols) or capture_id(dictionary, counters, windows, sample) != key:
        raise ValueError("corrupt Evolution capture")
    stats = [(mode, toggle, nz, valid) for _, mode, valid, toggle, nz in counters]
    return Observations(dictionary, symbols, stats, [(length, data) for _, _, length, data in windows])


def resolve(options, scratch, path):
    with snapshot(path) as (_, top, checksum, rows):
        cache_options = dict(options, evolution_db=checksum)
        options["profile"] = (path, checksum, scratch)
        print(f"grhsim: Evolution {top} {checksum} ({len(rows)} captures)", flush=True)
        return cache_options


def verify_profile(profile):
    path, expected, _ = profile
    with snapshot(path) as (db, _, checksum, rows):
        if checksum != expected:
            raise ValueError("Evolution database changed during generation")
        for key, *_ in rows:
            capture(db, key)


def prepare_profile(run, top, profile):
    path, expected, scratch = profile
    target = scratch / "target.symbols"
    run("grhsim-guide", f"-top={top}", f"-export-profile-symbols={target}")
    matcher = matcher_module()
    with snapshot(path) as (db, family, checksum, rows):
        if checksum != expected:
            raise ValueError("Evolution database changed during generation")
        if family != top:
            raise ValueError(f"Evolution database targets {family}, expected {top}")
        values = {name: (mass, prior, reader, writer) for name, mass, prior, reader, writer in
                  db.execute("SELECT name,mass,prior,reader,writer FROM state_work")}
        projected = {}

        def project(source, mapping):
            if not values:
                return
            for row, (dest, confidence) in zip(source, mapping, strict=True):
                if row[0] or not dest or row[1] not in values:
                    continue
                mass, *coefficients = values[row[1]]
                candidate = mass * confidence / 100
                if dest not in projected or candidate > projected[dest][0]:
                    projected[dest] = (candidate, *coefficients)

        specs, audit = matcher.prepare(rows, lambda key: capture(db, key), target, scratch, project)
        total = sum(v[0] for v in values.values())
        if specs and total and sum(v[0] for v in projected.values()) >= .9 * total:
            with (scratch / "state-work.tsv").open("x") as work, (scratch / "state-access.tsv").open("x") as access:
                for name, (mass, *coefficients) in sorted(projected.items()):
                    print(name, mass, sep="\t", file=work)
                    print(name, *coefficients, sep="\t", file=access)
            print(f"grhsim: projected {len(projected)} historical state costs", flush=True)
    report = dict(schema="grhsim-evolution-match-v1", family=family, top=top,
                  content_id=checksum, guide="bool-diff" if specs else "predefined", captures=audit)
    (scratch / "evolution-match.json").write_text(json.dumps(report, indent=2) + "\n")
    for item in audit:
        print(f"grhsim: Evolution {item['revision']} "
              f"{item['matched']}/{item['target']} {dict(item['counts'])}", flush=True)
    if not specs:
        print("grhsim: no usable profile matches, using the static guide", file=sys.stderr)
    return specs


def inspect(path, summary):
    history = history_module()
    if path.name.endswith(history.SLICE_SUFFIX):
        with history.open_slice(path) as (db, record, sample, blocks):
            names = ("start_eval", "length_evals", "window_evals", "stride_evals",
                     "end_eval_exclusive", "sampled_evals")
            states, = db.execute("SELECT count(*) FROM stat").fetchone()
            timed = bool(db.execute("SELECT 1 FROM attachment WHERE name='timing'").fetchone())
            gap = record.get("timing_gap_warmup_evals")
            cadence = record.get("timing_stride_calls", 1)
            if summary:
                start, _, window, stride, end, phases = sample
                print(f"{record['top']}  |  Evolution slice v1")
                print(f"Host CPU        {record['host_cpu']}")
                print(f"Revision        {record['revision'] or 'unknown'}")
                print(f"Eval range      [{start}, {end})")
                print(f"Sampling        {phases:,} evals in {blocks:,} windows (window {window}, stride {stride})")
                print(f"States          {states:,}")
                print(f"Task timing     {'yes' if timed else 'no'}")
                if gap is not None:
                    print(f"Timing policy   gaps after {gap} warmup evals, one in {cadence} calls")
                return
            extract(db, sample, blocks)
            print(json.dumps(dict(kind="evolution-slice", version=1, target=record["top"],
                                  revision=record["revision"], host_cpu=record["host_cpu"], firrtl=record["firrtl"], states=states,
                                  sampling=dict(zip(names, sample)), windows=blocks, has_timing=timed,
                                  timing_gap_warmup_evals=gap, timing_stride_calls=cadence), indent=2))
        return
    with snapshot(path) as (db, top, checksum, rows):
        sources, = db.execute("SELECT count(DISTINCT coalesce(nullif(revision,''),inputs)) FROM source").fetchone()
        hosts = [cpu for cpu, in db.execute("SELECT DISTINCT host_cpu FROM provenance ORDER BY host_cpu")]
        activity, = db.execute("SELECT count(DISTINCT revision) FROM provenance").fetchone()
        timings, timed = db.execute("SELECT count(*),count(DISTINCT revision) FROM timing_sources").fetchone()
        fitted, = db.execute("SELECT count(*) FROM state_work").fetchone()
        if summary:
            print(f"{top}  |  Evolution v1")
            print(f"Content ID          {checksum}")
            print(f"Host CPUs           {', '.join(hosts)}")
            print(f"Source revisions    {sources:,}")
            print(f"Activity revisions  {activity:,}")
            print(f"Timing revisions    {timed:,}")
            print(f"Timing records      {timings:,}")
            print(f"Captures            {len(rows):,}")
            print(f"Sampled evals       {db.execute('SELECT sum(sampled_evals) FROM capture').fetchone()[0]:,}")
            print(f"Replay windows      {db.execute('SELECT count(*) FROM window').fetchone()[0]:,}")
            print(f"Fitted states       {fitted:,}")
            return
        captures = []
        for key, revision, *_ in rows:
            item = capture(db, key)
            phases, = db.execute("SELECT sampled_evals FROM capture WHERE sha256=?", (key,)).fetchone()
            captures.append(dict(sha256=key, revision=revision, states=len(item.stats),
                                 phases=phases, windows=len(item.windows)))
        print(json.dumps(dict(kind="evolution", version=1, target=top, content_id=checksum,
                              hosts=hosts, captures=captures, state_work=dict(states=fitted, observations=timings)), indent=2))


def entrypoint():
    parser = argparse.ArgumentParser(prog="grhsim-evolution", allow_abbrev=False,
        usage="%(prog)s INPUT [INPUT ...] [-o NAME.grhsim.evolution.db]\n"
              "       %(prog)s inspect [--summary] FILE",
        description="Combine *.grhsim.evolution.slice.db files into TOP.grhsim.evolution.db.")
    try:
        if sys.argv[1:2] == ["inspect"]:
            parser.add_argument("--summary", action="store_true", help="show a short human-readable overview")
            parser.add_argument("path", type=Path)
            args = parser.parse_args(sys.argv[2:])
            inspect(args.path, args.summary)
        else:
            parser.add_argument("inputs", nargs="+", metavar="INPUT", type=Path, help="slice or directory")
            parser.add_argument("-o", "--output", type=Path, help="fresh aggregate database path")
            args = parser.parse_args()
            print(json.dumps(aggregate(history_module().find_slices(args.inputs), args.output)))
    except (OSError, ValueError, RuntimeError, sqlite3.Error, struct.error, TypeError, KeyError,
            IndexError, AttributeError, OverflowError, ZeroDivisionError) as exc:
        sys.exit(f"grhsim-evolution: {exc}")
