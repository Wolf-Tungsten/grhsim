"""Transactional source snapshots for opt-in incremental model generation."""

import hashlib
import json
import os
import re
from pathlib import Path


def digest(path, copy=None):
    checksum = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            checksum.update(block)
            if copy is not None:
                copy.write(block)
    return checksum.hexdigest()


def valid(path, expected):
    try:
        return not path.is_symlink() and path.is_file() and digest(path) == expected
    except OSError:
        return False


def encode(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":")).encode()


class Incremental:
    def __init__(self, output, scratch, request, options, file_lists, cli, wolvrix):
        self.output = output.resolve()
        self.cache = self.output / ".grhsim-incr"
        self.work = scratch / "incremental"
        self.staged = scratch / "snapshot"
        flags = request["slang_args"]
        libraries = [flags[index + 1] for index, flag in enumerate(flags) if flag == "-v"]
        sources = [source["path"] for source in request["sources"]]
        self.firrtl = [source["path"] for source in request["sources"] if source["language"] == "firrtl"]
        self.inputs = list(dict.fromkeys(sources + libraries + file_lists))
        self.direct = {Path(path).resolve() for path in sources + libraries}
        self.reusable = not options.get("simplify_stats") and not options.get("variant")
        self.skippable = self.reusable and "-y" not in flags
        self.pack_valid = False
        self.verified_backup = None
        package = Path(wolvrix.__file__).parent
        tools = [Path(cli), Path(__file__), *sorted(package.glob("*.so")), *sorted(package.rglob("*.py"))]
        if "evolution_db" in options or "collection" in options:
            tools.extend(Path(cli).with_name(name) for name in
                         ("grhsim_evolution.py", "grhsim_evolution_match.py", "grhsim_evolution_history.py"))
        self.key = hashlib.sha256(encode([str(Path.cwd()), request, options, self.inputs,
                                          [str(Path(path).resolve()) for path in self.inputs],
                                          [digest(path) for path in tools]])).hexdigest()
        self.previous = self.load()
        self.hashes = {name: digest(Path(name)) for name in self.inputs}

    def load(self):
        if self.cache.is_symlink() or (self.cache.exists() and not (self.cache / "GRHSIM").is_file()):
            raise ValueError(f"refusing to replace unrecognized snapshot directory {self.cache}")
        try:
            path = self.cache / "state.json"
            if not valid(path, (self.cache / "GRHSIM").read_text().strip()):
                return {}
            state = json.loads(path.read_bytes())
            if state.get("key") == self.key:
                return state
        except (OSError, ValueError):
            pass
        return {}

    def hit(self):
        state = self.previous
        if not self.skippable or not state.get("closed") or self.hashes != state["inputs"]:
            return False
        return self.intact()

    def intact(self):
        state = self.previous
        return (all(name == self.verified_backup or valid(self.cache / record["file"], record["sha256"])
                    for name, record in state["sources"].items())
                and all(valid(self.output / name, checksum) for name, checksum in state["outputs"].items())
                and (not state["pack"] or self.pack_valid or valid(self.cache / "modules.pack", state["pack"]))
                and (not state["interfaces"] or valid(self.cache / "interfaces.idx", state["interfaces"])))

    def prepare(self):
        self.work.mkdir()
        self.staged.mkdir(mode=0o700)
        share = self.cache / "share.cse"
        if self.previous.get("share") and valid(share, self.previous["share"]):
            (self.work / "previous.cse").symlink_to(share)
        if len(self.firrtl) == 1 and self.previous.get("interfaces"):
            record = self.previous["sources"][self.firrtl[0]]
            backup = self.cache / record["file"]
            index = self.cache / "interfaces.idx"
            if valid(backup, record["sha256"]) and valid(index, self.previous["interfaces"]):
                self.verified_backup = self.firrtl[0]
                (self.work / "previous.fir").symlink_to(backup)
                (self.work / "previous.idx").symlink_to(index)
                pack = self.cache / "modules.pack"
                if self.previous["pack"] and valid(pack, self.previous["pack"]):
                    self.pack_valid = True
                    (self.work / "previous.pack").symlink_to(pack)

    def hit_after_ingest(self):
        state = self.previous
        if not self.reusable or self.hashes != state.get("inputs"):
            return False
        if digest(self.work / "dependencies") != state.get("dependencies"):
            return False
        paths = self.dependencies()
        return (self.reusable and set(state["sources"]) == set(self.inputs).union(paths)
                and all(digest(Path(name)) == state["sources"][name]["sha256"] for name in paths)
                and self.intact())

    def dependencies(self):
        paths = set()
        for raw in (self.work / "dependencies").read_bytes().split(b"\0"):
            if not raw:
                continue
            kind, _, payload = os.fsdecode(raw).partition(":")
            if kind in ("firrtl", "generated-sv", "inline", "slang-arg", "specialization"):
                continue
            if kind not in ("sv", "blackbox", "annotation"):
                self.skippable = self.reusable = False
                continue
            name, marker, _ = payload.rpartition(":fnv1a64:")
            if kind == "blackbox":
                name = name.partition(":")[2]
            path = Path(name)
            if not marker or not path.is_file():
                self.skippable = False
                if not (kind == "sv" and marker and re.fullmatch(r"<unnamed_buffer[0-9]+>", name)):
                    self.reusable = False
            elif path.resolve() not in self.direct:
                self.skippable = False
                paths.add(str(path.resolve()))
        return sorted(paths)

    def stage(self, files):
        sources = {}
        for number, name in enumerate(self.inputs + self.dependencies()):
            path = Path(name)
            backup = self.staged / f"{number:05d}{path.suffix}"
            with backup.open("xb") as stream:
                checksum = digest(path, stream)
            if name in self.hashes and checksum != self.hashes[name]:
                raise RuntimeError(f"input changed during generation: {name}")
            sources[name] = {"file": backup.name, "sha256": checksum}
        index = self.work / "interfaces.idx"
        interfaces = None
        if index.is_file():
            interfaces = digest(index)
            index.replace(self.staged / index.name)
        share = self.work / "share.cse"
        share_digest = None
        if share.is_file():
            share_digest = digest(share)
            share.replace(self.staged / share.name)
        pack = self.work / "modules.pack"
        pack_digest = None
        if pack.is_file():
            pack_digest = digest(pack)
            pack.replace(self.staged / pack.name)
        state = encode(dict(key=self.key, inputs=self.hashes, closed=self.skippable, sources=sources, pack=pack_digest,
                            dependencies=digest(self.work / "dependencies"), share=share_digest,
                            outputs={file.name: digest(file) for file in files}, interfaces=interfaces))
        (self.staged / "state.json").write_bytes(state)
        (self.staged / "GRHSIM").write_text(hashlib.sha256(state).hexdigest())

    def publish(self):
        old = self.work / "old"
        if self.cache.exists():
            self.cache.rename(old)
        try:
            self.staged.rename(self.cache)
        except OSError:
            if old.exists():
                old.rename(self.cache)
            raise
