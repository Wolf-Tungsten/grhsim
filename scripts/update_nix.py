#!/usr/bin/env python3
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import urllib.request


def run(*args, cwd=None):
    return subprocess.run(
        args, cwd=cwd, check=True, text=True, capture_output=True
    ).stdout.strip()


def github(url):
    match = re.fullmatch(
        r"(?:https://github\.com/|git@github\.com:)([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+?)(?:\.git)?/?",
        url,
    )
    if not match:
        raise ValueError(f"unsupported GitHub repository URL: {url}")
    return match.groups()


def nar_hash(path):
    """Hash the NAR serialization, including executable bits and symlink targets."""
    digest = hashlib.sha256()

    def string(value):
        digest.update(struct.pack("<Q", len(value)))
        digest.update(value)
        digest.update(b"\0" * (-len(value) % 8))

    def node(path):
        string(b"(")
        string(b"type")
        if path.is_symlink():
            string(b"symlink")
            string(b"target")
            string(os.fsencode(os.readlink(path)))
        elif path.is_dir():
            string(b"directory")
            for child in sorted(path.iterdir(), key=lambda p: os.fsencode(p.name)):
                string(b"entry")
                string(b"(")
                string(b"name")
                string(os.fsencode(child.name))
                string(b"node")
                node(child)
                string(b")")
        elif path.is_file():
            string(b"regular")
            info = path.stat()
            if info.st_mode & stat.S_IXUSR:
                string(b"executable")
                string(b"")
            string(b"contents")
            digest.update(struct.pack("<Q", info.st_size))
            with path.open("rb") as stream:
                for block in iter(lambda: stream.read(1024 * 1024), b""):
                    digest.update(block)
            digest.update(b"\0" * (-info.st_size % 8))
        else:
            raise ValueError(f"unsupported NAR file type: {path}")
        string(b")")

    string(b"nix-archive-1")
    node(path)
    return "sha256-" + base64.b64encode(digest.digest()).decode()


def prefetch_python(url, expected_sha256=None):
    if not hasattr(tarfile, "data_filter"):
        raise ValueError(
            "archive prefetching without Nix requires Python with tarfile.data_filter (3.12+)"
        )
    with (
        tempfile.TemporaryFile() as download,
        tempfile.TemporaryDirectory() as directory,
    ):
        request = urllib.request.Request(url, headers={"User-Agent": "grhsim-update-nix"})
        digest = hashlib.sha256()
        with urllib.request.urlopen(request, timeout=120) as response:
            for block in iter(lambda: response.read(1024 * 1024), b""):
                download.write(block)
                digest.update(block)
        if expected_sha256 and digest.hexdigest() != expected_sha256.lower():
            raise ValueError(f"archive SHA256 does not match wheel.cmake: {url}")
        download.seek(0)
        with tarfile.open(fileobj=download) as archive:
            archive.extractall(directory, filter="data")
        root = Path(directory)
        entries = list(root.iterdir())
        # Match prefetch-file --unpack / fetchFromGitHub's single-root stripping.
        if len(entries) == 1 and entries[0].is_dir() and not entries[0].is_symlink():
            root = entries[0]
        return nar_hash(root)


def prefetch(url, expected_sha256=None):
    if shutil.which("nix") is None:
        return prefetch_python(url, expected_sha256)
    if expected_sha256:
        # Verify CMake's archive checksum before computing its unpacked NAR hash.
        expected = "sha256-" + base64.b64encode(bytes.fromhex(expected_sha256)).decode()
        archive = json.loads(
            run(
                "nix",
                "store",
                "prefetch-file",
                "--json",
                "--expected-hash",
                expected,
                url,
            )
        )
        url = Path(archive["storePath"]).as_uri()
    return json.loads(run("nix", "store", "prefetch-file", "--unpack", "--json", url))[
        "hash"
    ]


def update(root, check):
    flake = root / "flake.nix"
    original = flake.read_text()
    region = re.compile(
        r"(?m)^          # BEGIN GENERATED SOURCES: scripts/update_nix\.py\n"
        r".*?^          # END GENERATED SOURCES\n",
        re.DOTALL,
    )
    if len(list(region.finditer(original))) != 1:
        raise ValueError("expected one generated sources block in flake.nix")

    module = root / "wolvrix"
    top = Path(run("git", "rev-parse", "--show-toplevel", cwd=module)).resolve()
    if top != module.resolve():
        raise ValueError(
            "initialize Wolvrix first: git submodule update --init wolvrix"
        )
    revision = run("git", "rev-parse", "HEAD", cwd=module)
    owner, repo = github(
        run(
            "git",
            "config",
            "--file",
            ".gitmodules",
            "--get",
            "submodule.wolvrix.url",
            cwd=root,
        )
    )
    sources = [("wolvrix", owner, repo, revision, None, None)]
    for name in ("slang", "libfst"):
        path = f"external/{name}"
        entry = run("git", "ls-tree", revision, "--", path, cwd=module).split()
        if len(entry) != 4 or entry[:2] != ["160000", "commit"]:
            raise ValueError(f"{path} is not a gitlink in Wolvrix {revision}")
        owner, repo = github(
            run(
                "git",
                "config",
                "--blob",
                f"{revision}:.gitmodules",
                "--get",
                f"submodule.{path}.url",
                cwd=module,
            )
        )
        sources.append((name, owner, repo, entry[2], None, None))

    cmake = (root / "python-wheel/wheel.cmake").read_text()
    for name in ("fmt", "mimalloc"):
        declarations = re.findall(
            rf"FetchContent_Declare\s*\(\s*{name}\s+([^)]*)\)", cmake, re.IGNORECASE
        )
        if len(declarations) != 1:
            raise ValueError(
                f"expected one FetchContent_Declare({name}) in wheel.cmake"
            )
        url = re.search(r'\bURL\s+"?([^\s"]+)"?', declarations[0])
        checksum = re.search(
            r'\bURL_HASH\s+"?SHA256=([0-9a-fA-F]{64})\b', declarations[0]
        )
        if not url or not checksum:
            raise ValueError(
                f"{name} must declare an archive URL and SHA256 in wheel.cmake"
            )
        url = url.group(1)
        archive = re.fullmatch(
            r"https://codeload\.github\.com/([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)/tar\.gz/(?:refs/tags/)?([A-Za-z0-9_.+/-]+)",
            url,
        )
        if not archive:
            raise ValueError(f"unsupported CMake archive URL: {url}")
        owner, repo, revision = archive.groups()
        sources.append((name, owner, repo, revision, url, checksum.group(1)))

    lines = ["          # BEGIN GENERATED SOURCES: scripts/update_nix.py"]
    for name, owner, repo, revision, url, checksum in sources:
        print(f"Prefetching {name} ({revision})...", file=sys.stderr)
        url = url or f"https://codeload.github.com/{owner}/{repo}/tar.gz/{revision}"
        source_hash = prefetch(url, checksum)
        lines.append(f"          {name} = pkgs.fetchFromGitHub {{")
        for key, value in (
            ("owner", owner),
            ("repo", repo),
            ("rev", revision),
            ("hash", source_hash),
        ):
            lines.append(f"            {key} = {json.dumps(value)};")
        lines.append("          };")
    lines.append("          # END GENERATED SOURCES")
    updated = region.sub(lambda _: "\n".join(lines) + "\n", original)
    if updated == original:
        print("flake.nix sources are up to date.")
        return 0
    if check:
        print(
            "flake.nix sources are stale; run scripts/update_nix.py.", file=sys.stderr
        )
        return 1

    # Leave flake.nix intact if parsing or any prefetch fails.
    with tempfile.NamedTemporaryFile(
        mode="w", dir=root, prefix=".flake.nix.", delete=False
    ) as temp:
        temporary = Path(temp.name)
        temp.write(updated)
    try:
        temporary.chmod(flake.stat().st_mode & 0o777)
        os.replace(temporary, flake)
    finally:
        temporary.unlink(missing_ok=True)
    print("Updated flake.nix sources.")
    return 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(
        description="Update flake.nix sources from Git submodules and wheel.cmake.",
        epilog="When Nix is unavailable, download and hash archives with Python instead.",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="report stale sources without modifying flake.nix",
    )
    args = parser.parse_args()
    try:
        sys.exit(update(Path(__file__).resolve().parents[1], args.check))
    except subprocess.CalledProcessError as error:
        sys.exit(f"update-nix: {error.stderr.strip() or error}")
    except (OSError, ValueError, tarfile.TarError) as error:
        sys.exit(f"update-nix: {error}")
