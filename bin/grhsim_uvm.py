"""Elaborate a testbench once to select and specialize its GRHSIM instances."""

import argparse
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE if __package__ else HERE.parent
SVVM = ROOT / ("bin/svvm" if __package__ else "build/wolvrix/bin/svvm")
IDENT = r"[A-Za-z_][A-Za-z0-9_$]*"


def identifier(name):
    if not re.fullmatch(IDENT, name):
        raise ValueError(f"unsupported SystemVerilog identifier {name!r}")
    return name


def wrapper(top, dut, probes):
    ports = []
    for port in dut["ports"]:
        direction = "output logic" if port["output"] else "input wire"
        signed = " signed" if port["signed"] else ""
        ports.append(f"    {direction}{signed} [{port['width']-1}:0] {port['field']}")
    for i, width in enumerate(probes.values()):
        ports.append(f"    output wire [{width-1}:0] svvmProbe{i}")
    header = f"module {top}(\n" + ",\n".join(ports) + "\n);\n"
    if "flat_body" in dut:
        body = "".join(f"    logic {identifier(field)};\n" for field in dut.get("storage", {}).values())
        body += dut["flat_body"]
    else:
        params = ", ".join(f".{identifier(k)}({v})" for k, v in dut["parameters"].items())
        args = f" #({params})" if params else ""
        connections = {}
        for port in dut["ports"]:
            name = port["name"]
            element = re.fullmatch(rf"({IDENT})((?:\[-?\d+\])+)", name)
            if element:
                indices = re.findall(r"\[(-?\d+)\]", element[2])
                connections.setdefault(element[1], []).append((indices, port))
            else:
                connections[identifier(name)] = port["field"]
        wires = []
        body = ""
        for name, value in connections.items():
            if isinstance(value, list):
                first, last = value[0][0], value[-1][0]
                ranges = "".join(f"[{a}:{b}]" for a, b in zip(first, last, strict=True))
                port = value[0][1]
                array = port["field"] + "Array"
                signed = " signed" if port["signed"] else ""
                body += f"    wire{signed} [{port['width']-1}:0] {array} {ranges};\n"
                for indices, item in value:
                    lane = array + "".join(f"[{index}]" for index in indices)
                    lhs, rhs = (item["field"], lane) if item["output"] else (lane, item["field"])
                    body += f"    assign {lhs} = {rhs};\n"
                value = array
            wires.append(f".{name}({value})")
        wires = ", ".join(wires)
        body += f"    {identifier(dut['module'])}{args} dut({wires});"
    for i, path in enumerate(probes):
        signal = dut.get("storage", {}).get(path, path)
        body += f"\n    assign svvmProbe{i} = {signal};"
    return header + body + "\nendmodule\n"


def hdl_adapter(top, dut, model, probes, explicit):
    import csv
    prefix = top + "."
    entries = {}
    with (model / "backdoor-index.tsv").open() as stream:
        for row in csv.DictReader(stream, delimiter="\t"):
            if (row["value_kind"] != "logic" or row["shape"] != "[]" or
                    not row["path"].startswith(prefix)):
                continue
            name = row["path"][len(prefix):]
            if name in entries:
                raise ValueError(f"ambiguous backdoor register {name}")
            entries[name] = int(row["state_id"]), int(row["value_width"])
    lines = []
    for path in explicit:
        signal = dut.get("storage", {}).get(path, path)
        if signal not in entries or entries[signal][1] > 64:
            raise ValueError(f"not a retained scalar register up to 64 bits: {path}")
        state, width = entries[signal]
        full = dut["path"] + "." + path.removeprefix("" if "flat_body" in dut else "dut.")
        lines.append(f"    if (name == {json.dumps(full)}) return access({state}, {width});")
    cases = []
    for i, (path, width) in enumerate(probes.items()):
        signal = dut.get("storage", {}).get(path, path)
        if signal in entries:
            state, bits = entries[signal]
            if bits != width:
                raise ValueError(f"XMR width mismatch: {path}")
            action = f"""return (write ? dut.backdoor_write_logic({state}, words)
                          : dut.backdoor_read_logic({state}, words)) == Dut::BackdoorStatus::ok;"""
        else:
            field = f"dut.svvmProbe{i}"
            read = (f"*data = {field};" if width <= 64 else
                    f"static_assert(sizeof({field}) == {(width+63)//64} * sizeof(*data));\n"
                    f"        std::memcpy(data, &{field}, sizeof({field}));")
            action = f"if (write) return false;\n        {read}\n        return true;"
        cases.append(f"    case {i}:\n        if (count != {(width+63)//64}) return false;\n        {action}")
    xmr = """
extern "C" bool svvm_model_xmr_v1(void* instance, std::size_t index, std::uint64_t* data,
                                  std::size_t count, bool write) {
    auto& dut = *static_cast<Instance*>(instance);
    std::span<std::uint64_t> words(data, count);
    switch (index) {
""" + "\n".join(cases) + """
    default: return false;
    }
}
""" if cases else ""
    if not lines:
        return xmr
    return xmr + """
#include <string_view>
extern "C" unsigned svvm_model_hdl_v1(void* instance, const char* path, std::uint64_t* data, bool write) {
    auto& dut = *static_cast<Instance*>(instance);
    auto access = [&](unsigned index, unsigned width) {
        if (!data) return width;
        std::span<std::uint64_t> words(data, 1);
        auto status = write ? dut.backdoor_write_logic(index, words) : dut.backdoor_read_logic(index, words);
        return status == Dut::BackdoorStatus::ok ? width : 0u;
    };
    std::string_view name(path);
""" + "\n".join(lines) + "\n    return 0;\n}\n"


def debug_adapter(dut, generation):
    trace = "waveform" in generation
    coverage = "coverage" in generation
    if not trace and not coverage:
        return ""
    code = ""
    if trace:
        aliases = ",\n".join(f'        {{{json.dumps(port["field"])}, {json.dumps(port["name"])}}}'
                             for port in dut["ports"])
        target = "debug->" if "nets" in generation else ""
        code += f"""
#include <unordered_map>
#include <string_view>
namespace {{
const char* portName(const char* field) {{
    static const std::unordered_map<std::string_view, const char*> names{{
{aliases}
    }};
    auto entry = names.find(field);
    return entry == names.end() ? field : entry->second;
}}
void openTrace(void* instance, const char* path, int timescale) {{
    static_cast<Instance*>(instance)->{target}configure_waveform(true, path, {{timescale, model.module, portName}});
}}
void dumpTrace(void* instance, std::uint64_t time) {{
    static_cast<Instance*>(instance)->{target}dump_waveform(time);
}}
}}
"""
    if coverage:
        code += """
static void writeCoverage(void* instance, const char* path) {
    static_cast<Instance*>(instance)->debug->write_coverage(path);
}
"""
    return code + f"""
extern "C" const wolvrix::svvm::ModelDebug* svvm_model_debug_v1() {{
    static constexpr wolvrix::svvm::ModelDebug hooks{{
        {"openTrace, dumpTrace" if trace else "nullptr, nullptr"},
        {"writeCoverage" if coverage else "nullptr"}
    }};
    return &hooks;
}}
"""


def adapter(top, dut, generation):
    observe = "nets" in generation or "coverage" in generation
    ports, drive, read = [], [], []
    offset = 0
    for port in dut["ports"]:
        name = json.dumps(port["name"])
        ports.append(f"    {{{name}, {port['width']}, {str(port['output']).lower()}}},")
        words = (port["width"] + 63) // 64
        field = f"dut.{port['field']}"
        if words > 1:
            # Public wide fields are unsigned _BitInt rounded up to whole words.
            target = read if port["output"] else drive
            target.append(f"    static_assert(std::endian::native == std::endian::little && "
                          f"sizeof({field}) == {words} * sizeof(*values));")
            dst, src = f"&{field}", f"values + {offset}"
            if port["output"]:
                dst, src = src, dst
            target.append(f"    std::memcpy({dst}, {src}, sizeof({field}));")
        elif port["output"]:
            read.append(f"    values[{offset}] = {field};")
        else:
            drive.append(f"    {field} = values[{offset}];")
        offset += words
    return f"""#include "grhsim_{top}.hpp"
#include "svvm/model.hpp"
#include <bit>
#include <cstring>
#include <memory>
#include <optional>

namespace {{
using namespace wolvrix::svvm;
using Dut = GrhSIM_{top};
struct Instance : Dut {{
    using Dut::Dut;
    {"std::optional<Dut::Debug> debug;" if observe else ""}
}};
constexpr ModelPort ports[] = {{
{os.linesep.join(ports)}
}};

void* create() {{
    auto instance = std::make_unique<Instance>(Dut::RuntimeOptions{{
        .instancePath = {json.dumps(dut["path"])},
        .scopePrefixToStrip = {json.dumps("" if "flat_body" in dut else "dut")}
    }});
    instance->init();
    {"instance->debug.emplace(*instance);" if observe else ""}
    return instance.release();
}}

void evaluate(void* instance, std::uint64_t* values) {{
    auto& dut = *static_cast<Instance*>(instance);
{os.linesep.join(drive)}
    dut.{"debug->" if observe else ""}eval();
{os.linesep.join(read)}
}}

constexpr Model model{{{json.dumps(dut['path'])}, ports, std::size(ports), create,
                      [](void* p) {{ delete static_cast<Instance*>(p); }}, evaluate}};
}}

extern "C" const wolvrix::svvm::Model* svvm_model_v1() {{
    return &model;
}}
"""


def invoke(command):
    result = subprocess.run(command)
    if result.returncode:
        raise RuntimeError(f"{command[0]} exited with status {result.returncode}")


def build(argv, read_inputs, emit_model, debug_arguments, debug_generation, query_installation):
    parser = argparse.ArgumentParser(prog="grhsim --uvm", allow_abbrev=False,
        description="Build simv from one SV file list. Select each RTL subtree by elaborated path.",
        epilog="Inputs: FILE, -f LIST, -F LIST, -I DIR, -D NAME[=VALUE], -y DIR, -v FILE. "
               "Use --run -- +UVM_TESTNAME=... to launch immediately.")
    parser.add_argument("--uvm", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--top", "--top-module", required=True)
    parser.add_argument("--dut", required=True, action="append", metavar="TOP.INSTANCE",
                        help="compile this instance and its descendants as RTL (repeatable)")
    parser.add_argument("--Mdir", type=Path, default=Path("obj_dir"))
    parser.add_argument("--uvm-core", type=Path, default=os.getenv("UVM_CORE") or None,
                        help="UVM Core directory containing src/uvm_pkg.sv (default: UVM_CORE)")
    parser.add_argument("--svvm", type=Path, default=os.getenv("SVVM_BIN", SVVM))
    parser.add_argument("--sv-lib", type=Path, action="append", default=[])
    parser.add_argument("--backdoor-path", action="append", default=[],
                        help="expose an integral DUT register up to 64 bits to UVM HDL (repeatable)")
    parser.add_argument("--x-input-zero", action="store_true",
                        help="map unknown DUT input bits to zero, with a warning per port")
    parser.add_argument("--seed", type=int, default=1)
    debug_arguments(parser)
    parser.add_argument("-G", action="append", default=[], metavar="NAME=VALUE")
    parser.add_argument("--run", action="store_true", help="run the generated simv after building")
    split = argv.index("--") if "--" in argv else len(argv)
    args, inputs = parser.parse_known_args(argv[:split])
    generation = debug_generation(parser, args)
    plusargs = argv[split + 1:]
    if not 0 <= args.seed < 2**32:
        parser.error("--seed must fit in an unsigned 32-bit integer")
    if plusargs and not args.run:
        parser.error("use --run for simulation arguments")
    identifier(args.top)
    for path in args.dut:
        if not path.startswith(args.top + ".") or not re.fullmatch(r"[A-Za-z0-9_.$\[\]-]+", path):
            parser.error(f"expected a DUT path below {args.top}: {path}")
    svvm = args.svvm.resolve()
    if not svvm.is_file() or not os.access(svvm, os.X_OK):
        parser.error(f"missing {svvm}, reinstall GRHSIM or set SVVM_BIN")
    sources, flags = [], []
    read_inputs(inputs, Path.cwd(), sources, flags, [])
    if not sources or any(s["language"] != "sv" for s in sources):
        parser.error("expected SystemVerilog or Verilog sources")
    packages = [Path(s["path"]).resolve() for s in sources if Path(s["path"]).name == "uvm_pkg.sv"]
    if len(packages) > 1:
        parser.error("multiple uvm_pkg.sv sources")
    if packages:
        core = packages[0].parents[1]
    else:
        if args.uvm_core is None:
            parser.error("set UVM_CORE or pass --uvm-core to a directory containing src/uvm_pkg.sv")
        core = args.uvm_core.resolve()
        package = core / "src/uvm_pkg.sv"
        if not package.is_file():
            parser.error(f"missing {package}, check UVM_CORE or --uvm-core")
        sources.insert(0, dict(language="sv", path=str(package)))
    flags = ["--allow-virtual-arg-name-mismatch", "--timescale", "1ns/1ps",
             "-I", str(core / "src"), *flags]
    defines = {part.partition("=")[0] for flag in flags if flag.startswith(("-D", "+define+"))
               for part in (flag[2:] if flag.startswith("-D") else flag[8:]).split("+")}
    output = args.Mdir.resolve()
    output.mkdir(exist_ok=True, parents=True)
    simv = output / "simv"
    marker = "#!/bin/sh\n# Generated by grhsim --uvm\n"
    if simv.is_symlink() or (simv.exists() and not simv.is_file()):
        raise ValueError(f"refusing to overwrite {simv}")
    if simv.exists():
        with simv.open("rb") as previous:
            if previous.read(len(marker)) != marker.encode():
                raise ValueError(f"refusing to overwrite {simv}")
    work = Path(tempfile.mkdtemp(dir=output, prefix="svvm-"))
    plan = work / "partition.json"
    cmd = [str(svvm), "--single-unit", "--top", args.top, *flags, *("-G" + p for p in args.G)]
    for path in args.dut:
        cmd.extend(["--dut", path])
    cmd.extend(s["path"] for s in sources)
    invoke([*cmd, "--partition", str(plan)])
    make = ["make", "--no-print-directory", "-C", str(ROOT)]
    model_flags = []
    if "waveform" in generation:
        model_flags = [f"MODEL_FST_INCLUDE={query_installation('--fst-include')}",
                       f"MODEL_FST_LIBRARY={query_installation('--fst-library')}"]
    for path in args.backdoor_path:
        prefix = next((d + "." for d in args.dut if path.startswith(d + ".")), None)
        if not prefix:
            parser.error(f"backdoor path must be below a selected DUT: {path}")
        for part in path[len(prefix):].split("."):
            identifier(part)
    cmd.extend(["--check-partition", str(plan)])
    for index, dut in enumerate(json.loads(plan.read_text())["instances"]):
        top = f"SvvmDut{index}"
        model = work / top
        model.mkdir()
        rtl = model / "wrapper.sv"
        prefix = dut["path"] + "."
        base = "" if "flat_body" in dut else "dut."
        explicit = [base + p[len(prefix):] for p in dict.fromkeys(args.backdoor_path) if p.startswith(prefix)]
        probes = {}
        for name, width in dut.get("xmr", {}).items():
            if not re.fullmatch(rf"{IDENT}(?:\[-?\d+\])*(?:\.{IDENT}(?:\[-?\d+\])*)*", name):
                raise ValueError(f"unsupported DUT XMR: {prefix}{name}")
            probes[base + name] = width
        # Keep automatic XMR slots first, in the exact order of the plan.
        rtl.write_text(wrapper(top, dut, probes | {p: 64 for p in explicit if p not in probes}))
        print(f"grhsim: {dut['path']} ({dut['module']}) -> {top}", flush=True)
        request = dict(sources=[*sources, dict(language="sv", path=str(rtl))],
                       tops=[top], slang_args=flags)
        options = generation.copy()
        if "coverage" in options and "flat_body" not in dut:
            options["coverage-skip-module"] = top
        backdoor = bool(probes or explicit)
        emit_model(top, model, {"generation": options, "backdoor": backdoor}, request)
        hook = hdl_adapter(top, dut, model, probes, explicit) if backdoor else ""
        (model / "adapter.cpp").write_text(adapter(top, dut, generation) + debug_adapter(dut, generation) + hook)
        invoke([*make, "svvm-partition-model", f"MODEL_DIR={model}", f"MODEL_TOP={top}", *model_flags])
        cmd.extend(["--sv-lib", str(model / "model.so")])
    if not defines.intersection({"UVM_NO_DPI", "UVM_REGEX_NO_DPI"}):
        invoke([*make, "svvm-partition-dpi", f"UVM_CORE={core}", f"MODEL_DIR={work}"])
        cmd.extend(["--sv-lib", str(work / "regex.so")])
    for lib in args.sv_lib:
        cmd.extend(["--sv-lib", str(lib.resolve())])
    if args.x_input_zero:
        cmd.append("--x-input-zero")
    launcher = work / "simv"
    launcher.write_text(marker + f"""seed={args.seed}
debug_dir={shlex.quote(str(output))}
replay=
while [ "$#" -gt 0 ]; do
    case "$1" in
        --seed) seed=${{2:?missing seed}}; shift 2 ;;
        --debug-dir) debug_dir=${{2:?missing directory}}; shift 2 ;;
        --random-replay) replay=${{2:?missing file}}; shift 2 ;;
        --) shift; break ;;
        *) break ;;
    esac
done
case "$debug_dir" in
    /*) ;;
    *) debug_dir="$PWD/$debug_dir" ;;
esac
cd {shlex.quote(str(Path.cwd()))} || exit 1
exec {shlex.join(cmd)} --seed "$seed" --debug-dir "$debug_dir" ${{replay:+--random-replay "$replay"}} -- "$@"
""")
    launcher.chmod(0o755)
    launcher.replace(simv)
    print(f"grhsim: partition {plan}\ngrhsim: generated {simv}", flush=True)
    if args.run:
        invoke([str(simv), *plusargs])
