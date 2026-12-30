"""Publish a verified GRHSIM wheel from the main branch."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tomllib

HERE = Path(__file__).resolve().parent
BUILD = HERE.parent / "build/wheel"
REPO = "Wolf-Tungsten/grhsim"
PLATFORM = "cp310-cp310-manylinux_2_35_x86_64"


def run(*args):
    return subprocess.check_output(args, cwd=HERE.parent, text=True).strip()


def api(path, *args):
    return json.loads(run("gh", "api", "--hostname", "github.com", f"repos/{REPO}{path}", *args))


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_source(commit):
    require(run("git", "branch", "--show-current") == "main", "Switch to main")
    require(not run("git", "status", "--porcelain", "--ignore-submodules=none"),
            "Commit changes and check submodule versions first")
    require(run("git", "rev-parse", "HEAD") == commit == api("/commits/main")["sha"],
            "HEAD must match GitHub main")


def check_tag(tag):
    tags = api(f"/git/matching-refs/tags/{tag}")
    require(not any(ref["ref"] == f"refs/tags/{tag}" for ref in tags), f"Tag {tag} already exists")


def check_available(tag):
    check_tag(tag)
    releases = run("gh", "api", "--hostname", "github.com", "--paginate",
                   f"repos/{REPO}/releases?per_page=100", "--jq", ".[].tag_name")
    require(tag not in releases.splitlines(), f"Release or draft {tag} already exists")


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def prepare_assets(version, build=None):
    build = build or BUILD
    wheel = build / "dist" / f"grhsim-{version}-{PLATFORM}.whl"
    report = build / "audit" / (wheel.name + ".json")
    audit = json.loads(report.read_text())
    require(audit["wheel"] == wheel.name and audit["tags"] == [PLATFORM]
            and audit["errors"] == [] and audit["sha256"] == digest(wheel),
            "Wheel does not match the successful audit")
    dest = build / "publish" / f"v{version}"
    dest.mkdir(parents=True, exist_ok=True)
    files = [dest / wheel.name, dest / "wheel-audit.json"]
    shutil.copyfile(wheel, files[0])
    shutil.copyfile(report, files[1])
    sums = dest / "SHA256SUMS"
    sums.write_text("".join(f"{digest(file)}  {file.name}\n" for file in files))
    return [*files, sums]


def notes(tag, wheel, wolvrix):
    return f"""High-performance RTL simulation for large designs with mixed FIRRTL and SystemVerilog inputs.

### What's new in {tag}

- Speed up full generation of large FIRRTL models with parallel lowering and improvements to flattening, simplification and partitioning.
- Add `--incr` to the first and subsequent `--cc` runs with the same `--Mdir` to reuse generation work. Keep `.grhsim-incr/` private because it contains copies of your inputs. C++ compilation still uses the generated Makefile.
- Support [FIRRTL full-reset and exclusion annotations](https://github.com/{REPO}/blob/{tag}/docs/model.md#firrtl-with-inline-sv), FIRRTL `{{{{HierarchicalModuleName}}}}` and per-instance SystemVerilog `%m`.
- Accept FIRRTL 4.0.0 inputs in the supported syntax subset. Skip probe forwarding for disabled layers (#10). For an explicit `enablelayer`, include the required path as shown in the [XiangShan guide](https://github.com/{REPO}/blob/{tag}/docs/xiangshan.md#kunminghu-v3-with-a-layered-difftest-gateway).

### Simulation modes

- [UVM testbenches](https://github.com/{REPO}/blob/{tag}/docs/uvm.md) (experimental): set `UVM_CORE` to your own UVM source tree. Use `grhsim --uvm --trace-fst --coverage` to capture DUT waveforms, RTL coverage and testbench bin counts. Use `$dumpvars` for a VCD of DUT ports.
- FIRRTL: resolve choice parameters and `paraminstchoice` per instance without converting to SystemVerilog.
- [Four-state RTL](https://github.com/{REPO}/blob/{tag}/docs/four-state.md) (experimental): use `--logic-domain 4state` for X/Z tracking. Ordinary RTL and the UVM DUT interface remain two-state by default.

### Install on x86-64 Linux

Use CPython 3.10 and glibc 2.35 or newer. The Ubuntu 22.04 test image
includes Clang 22.1.8, GNU Make and zlib development files (`zlib1g-dev`).

```sh
python3 -m pip install https://github.com/{REPO}/releases/download/{tag}/{wheel}
grhsim --version
grhsim --uvm --help
grhsim --skill-path
```

The wheel includes Wolvrix bindings, libfst, examples, coverage tools and the GRHSIM skill.
Use `grhsim --cflags` and `grhsim --ldflags` for waveform builds with system zlib.

[User guide](https://github.com/{REPO}/blob/{tag}/README.md) · [Wolvrix {wolvrix[:10]}](https://github.com/Wolf-Tungsten/wolvrix/commit/{wolvrix})
"""


def verify(release, tag, commit, files, draft):
    require(release["tag_name"] == tag and release["target_commitish"] == commit
            and release["draft"] == draft and not release["prerelease"], "Unexpected release state")
    expected = {file.name: "sha256:" + digest(file) for file in files}
    actual = {a["name"]: a.get("digest") for a in release["assets"] if a["state"] == "uploaded"}
    require(len(release["assets"]) == len(files) and expected == actual, "GitHub asset digest mismatch")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["package", "publish-check", "publish-draft", "publish"])
    parser.add_argument("--build-dir", type=Path, help="local package output only")
    args = parser.parse_args()
    mode = args.mode
    version = tomllib.loads((HERE / "pyproject.toml").read_text())["project"]["version"]
    require(re.fullmatch(r"\d+\.\d+\.\d+", version), "Expected a stable X.Y.Z version")
    if mode == "package":
        for asset in prepare_assets(version, args.build_dir):
            print(asset)
        return
    if args.build_dir is not None:
        parser.error("--build-dir is only valid with package")
    tag = "v" + version
    commit = run("git", "rev-parse", "HEAD")
    check_source(commit)
    require(api("")["permissions"]["push"], f"Write access to {REPO} required")
    check_available(tag)
    wolvrix = run("git", "rev-parse", "HEAD:wolvrix")
    run("gh", "api", "--hostname", "github.com", f"repos/Wolf-Tungsten/wolvrix/commits/{wolvrix}", "--silent")
    print(f"Ready to publish {REPO} {tag} at {commit}", flush=True)
    if mode == "publish-check":
        return

    subprocess.run(["make", "release"], cwd=HERE, check=True)
    files = prepare_assets(version)
    check_source(commit)
    check_available(tag)
    draft = api("/releases", "-f", f"tag_name={tag}", "-f", f"target_commitish={commit}",
                "-f", f"name=GRHSIM {tag}", "-F", "draft=true", "-F", "generate_release_notes=true",
                "-f", "body=" + notes(tag, files[0].name, wolvrix))
    path = f"/releases/{draft['id']}"
    print(f"Draft: {draft['html_url']}", flush=True)
    subprocess.run(["gh", "release", "upload", tag, *files, "--repo", f"github.com/{REPO}"], check=True)
    verify(api(path), tag, commit, files, True)
    print("Verified all three GitHub asset digests", flush=True)
    if mode == "publish":
        check_tag(tag)
        release = api(path, "--method", "PATCH", "-F", "draft=false")
        verify(release, tag, commit, files, False)
        require(api(f"/commits/{tag}")["sha"] == commit, "Published tag differs from HEAD")
        print(release["html_url"])


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        sys.exit(f"Publication failed: {error}")
