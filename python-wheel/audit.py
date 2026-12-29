"""Check GRHSIM wheels against the Jammy CPython 3.10 release target."""
from email.parser import BytesParser
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import re
import subprocess
import sys
from zipfile import BadZipFile, ZipFile

from elftools.elf.elffile import ELFFile
from elftools.common.exceptions import ELFError
from packaging.tags import parse_tag
from packaging.utils import parse_wheel_filename


def inspect_elf(data):
    elf = ELFFile(BytesIO(data))
    if elf["e_machine"] != "EM_X86_64" or elf["e_type"] != "ET_DYN":
        raise ValueError("expected an x86-64 shared object or PIE")
    dynamic = elf.get_section_by_name(".dynamic")
    if dynamic is None:
        raise ValueError("missing ELF dynamic section")
    needed, paths = [], []
    for tag in dynamic.iter_tags():
        if tag.entry.d_tag == "DT_NEEDED":
            needed.append(tag.needed)
        elif tag.entry.d_tag in ("DT_RUNPATH", "DT_RPATH"):
            paths.extend(getattr(tag, tag.entry.d_tag[3:].lower()).split(":"))
    return {"needed": needed, "search_paths": paths}


def check_zlib(files):
    for path in files:
        if re.fullmatch(r"zlib\.h|zconf\.h|libz(?:-[\da-f]+)?\.(?:a|so(?:\.\d+)*)", Path(path).name):
            raise ValueError(f"wheel must use system zlib, found {path}")


def inspect_wheel(path):
    name, version, _, tags = parse_wheel_filename(path.name)
    if name != "grhsim":
        raise ValueError("unexpected distribution name")
    with ZipFile(path) as archive:
        check_zlib(archive.namelist())
        if not archive.read("grhsim/skills/grhsim/SKILL.md").strip():
            raise ValueError("empty GRHSIM skill")
        metadata = archive.read(f"grhsim-{version}.dist-info/WHEEL")
        headers = BytesParser().parsebytes(metadata)
        declared = {tag for value in headers.get_all("Tag", []) for tag in parse_tag(value)}
        if declared != tags:
            raise ValueError("filename and WHEEL tags differ")
        libraries = {p: inspect_elf(archive.read(p)) for p in archive.namelist()
                     if p == "grhsim/bin/svvm" or re.search(r"\.so(?:\.\d+)*$", p)}
    result = subprocess.run(["auditwheel", "show", "--json", str(path)],
                            check=True, stdout=subprocess.PIPE)
    return {"wheel": path.name, "sha256": sha256(path.read_bytes()).hexdigest(),
            "tags": sorted(map(str, tags)), "libraries": libraries,
            "auditwheel": json.loads(result.stdout)}


def violations(report):
    abi = report["auditwheel"]
    platform = abi["overall_tag"]
    match = re.fullmatch(r"manylinux_2_(\d+)_x86_64", platform)
    if not match or int(match[1]) > 35 or abi["unsupported_isa"]:
        yield f"incompatible with baseline x86-64 Ubuntu 22.04 ({platform})"
    if abi["external_libs"]:
        yield f"unbundled external libraries: {abi['external_libs']}"
    for tag in report["tags"]:
        claimed = re.fullmatch(r"cp310-cp310-manylinux_2_(\d+)_x86_64", tag)
        if not claimed or not match or not int(match[1]) <= int(claimed[1]) <= 35:
            yield f"unsupported or inaccurate wheel tag: {tag}"
    libs = report["libraries"]
    if "grhsim/bin/svvm" not in libs:
        yield "missing SVVM executable"
    for name in ("_wolvrix.so", "libwolvrix-lib.so"):
        if f"grhsim/wolvrix/{name}" not in libs:
            yield f"missing {name}"
    for name, info in libs.items():
        if any(dep.startswith("libstdc++.so") or "/" in dep for dep in info["needed"]):
            yield f"{name}: dynamic libstdc++ or path in DT_NEEDED"
        if name == "grhsim/bin/svvm":
            if info["search_paths"]:
                yield f"{name}: unexpected runtime search path"
        elif info["search_paths"] != ["$ORIGIN"]:
            yield f"{name}: expected only $ORIGIN in runtime search path"


def main():
    wheels = sorted(Path("/wheels").glob("grhsim-*.whl"))
    if not wheels:
        sys.exit("No GRHSIM wheels found. Run make wheel first or set WHEEL_DIR.")
    failed = False
    for path in wheels:
        output = Path("/reports") / (path.name + ".json")
        try:
            report = inspect_wheel(path)
            report["errors"] = list(violations(report))
            print(f"{path.name} -> {report['auditwheel']['overall_tag']}")
            print(f"SHA256 {report['sha256']}")
            for name, info in report["libraries"].items():
                print(f"  {name}: {', '.join(info['needed'])}")
        except (BadZipFile, ELFError, KeyError, ValueError, subprocess.CalledProcessError) as error:
            report = {"wheel": path.name, "errors": [str(error)]}
        output.write_text(json.dumps(report, indent=2) + "\n")
        if not report["errors"]:
            print(f"PASS  build/wheel/audit/{output.name}")
        for error in report["errors"]:
            print(f"{path.name}: {error}", file=sys.stderr)
            failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
