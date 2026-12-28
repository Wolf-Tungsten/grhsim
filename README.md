# GRHSIM

GRHSIM uses [Wolvrix](https://github.com/Wolf-Tungsten/wolvrix) to turn
mixed FIRRTL, SystemVerilog and Verilog designs into two-state C++20 models.

**v0.5.0 highlights:** [FST tracing](docs/waveform.md) now reuses unchanged
values and shares handles across aliases. The default scope skips large
declarations; use `--trace-level all` to include them. Trace levels control
what the observer tries to reconstruct, not simulation optimizations. Generated models
also support [LightSSS replay on Linux](docs/xiangshan.md#lightsss-replay)
with a compatible DiffTest adapter. Rebuild with `EMU_TRACE=fst` before
using `--enable-fork`.

[1. Install](#1-install) · [2. Quick start](#2-quick-start) · [3. User Guide](#3-user-guide) · [4. Performance](#4-performance)

## 1. Install

Choose one installation method.

| Method | When to use it |
| --- | --- |
| [Prebuilt wheel](#11-install-a-prebuilt-wheel) | Install the release in a compatible Python environment. |
| [Source checkout](#12-build-from-source) | Build and test local changes to Wolvrix. |
| [Nix on Linux](#13-build-with-nix-on-linux) | Build with pinned dependencies or run the examples in a development shell. |

### 1.1 Install a prebuilt wheel

Download a wheel from [GitHub Releases](https://github.com/Wolf-Tungsten/grhsim/releases/latest).
The wheel targets CPython 3.10 on x86-64 Linux with glibc 2.35 or newer.
We test on Ubuntu 22.04 with Clang 22.1.8, GNU Make and `zlib1g-dev`.
To install v0.5.0 directly, run:

```sh
python3 -m pip install https://github.com/Wolf-Tungsten/grhsim/releases/download/v0.5.0/grhsim-0.5.0-cp310-cp310-manylinux_2_35_x86_64.whl
grhsim --version
grhsim-coverage --help
```

For offline installation, download the wheel, `wheel-audit.json` and
`SHA256SUMS` from the same release. In the download directory, run
`sha256sum -c SHA256SUMS` and then `python3 -m pip install --no-index ./grhsim-*.whl`.

The wheel includes private Wolvrix bindings, `fstapi.h` and the libfst static
archive. The test image provides
system zlib, so no additional apt packages are needed. On other Ubuntu
hosts, install `zlib1g-dev` before building waveform support. To record an FST
waveform without a source checkout, use the
[standalone Makefile](docs/waveform.md#standalone-makefile).

The wheel includes the [GRHSIM skill](skills/grhsim/SKILL.md) and its
reference guides. Run `grhsim --skill-path` to get the installed file path
and give it to your coding agent. To read it directly, run
`cat "$(grhsim --skill-path)"`.

See the [wheel build and release guide](python-wheel/README.md) for maintainer instructions.

### 1.2 Build from source

The standalone example needs a C++20 compiler, CMake 3.26 or newer,
Python 3.9 or newer and the development libraries below. We tested
x86-64 Ubuntu 24.04 LTS with Clang 22.1.2, CMake 3.28.3 and Python 3.12.3.
XiangShan has [additional dependencies](docs/xiangshan.md).

#### 1.2.1 Install the build dependencies

```sh
sudo apt update
sudo apt install -y bash git ca-certificates build-essential cmake ninja-build pkg-config clang \
    python3 python3-venv python3-pip python3-dev zlib1g-dev
```

GRHSIM requires Clang for generated models and ProgSynth tests. GCC is not
supported. The default compilers are `clang` and `clang++`. To use a separate LLVM
installation, put its `bin` directory first on `PATH` before running the
installer. Use the same toolchain when compiling generated models.

#### 1.2.2 Build GRHSIM in the checkout

If you already have the repository, run `./install.sh` from its root.

```sh
git clone https://github.com/Wolf-Tungsten/grhsim.git
cd grhsim
./install.sh
```

The installer initializes the pinned Git submodules, creates `build/venv`
and builds the Wolvrix Python bindings and FST library. The first build
needs network access for Git, Python and CMake dependencies. It uses four
build jobs by default. On a memory-constrained host, run
`CMAKE_BUILD_PARALLEL_LEVEL=2 ./install.sh`.

#### 1.2.3 Put the launcher on PATH

Run these commands from the GRHSIM checkout. Check that `command -v`
points to this checkout's `bin/grhsim`.

```sh
export GRHSIM_HOME="$PWD"
export PATH="$GRHSIM_HOME/bin:$PATH"
command -v grhsim
grhsim --version
grhsim --help
```

The launcher selects its own Python environment. Keep `bin/`, `build/`, `skills/`, `docs/`
and `wolvrix/` together. For new shells, repeat the exports or put them
in your shell profile with the absolute checkout path in `GRHSIM_HOME`.
After updating the checkout, rerun `./install.sh` to rebuild its dependencies.

### 1.3 Build with Nix on Linux

Start in the GRHSIM checkout with GNU Make and Nix installed. The Make
targets enable `nix-command` and `flakes`. Nix fetches the Wolvrix revision
pinned in `flake.nix` and ignores local changes in `wolvrix/`. You can skip
submodule initialization and `./install.sh`.

To build the package, run the following commands. The `result` symlink
points to the package in the Nix store.

```sh
make nix-build
./result/bin/grhsim --version
./result/bin/grhsim-coverage --help
```

To run the examples, you can go straight to the development shell.
It puts GRHSIM, Clang and GNU Make on `PATH` and provides zlib.

```sh
make nix-shell
# Inside the Nix shell
grhsim --version
make example example-debug
```

Compare the accumulator output with the [expected values](#23-check-the-result).
The debug example writes a waveform to `build/debug/accumulator.fst` and a
coverage report to `build/debug/html/index.html`. Run `exit` to leave the shell.

Other flakes can add `inputs.grhsim.url = "github:Wolf-Tungsten/grhsim";`
and include `grhsim.packages.${system}.default` in their shell packages.

#### Maintaining source pins

After updating the Wolvrix submodule or the dependency declarations in
`python-wheel/wheel.cmake`, run `make update-nix` and commit the updated
`flake.nix` alongside the change. Use a Wolvrix commit available on GitHub.
The updater reads the checked-out submodule HEAD and downloads source
archives. It can run without Nix using Python 3.12 or newer.

Run `make check-nix` to verify source pins without editing files, or
`make nix-check` to also validate the flake and run both shell examples.
Both checks require the Wolvrix submodule and network access. The separate
`flake.lock` pins nixpkgs.

## 2. Quick start

Use [`--threads N`](docs/model.md#simulation-threads) for parallel
simulation and [`--backdoor`](docs/backdoor.md) to read or write
model state between evaluations. Select FIRRTL verification layers with
[`--firrtl-layer`](docs/xiangshan.md#kunminghu-v3-with-a-layered-difftest-gateway).
The default is one simulation thread with backdoor access disabled.

Since v0.2.0, pass FIRRTL containing embedded BoringUtils
`SourceAnnotation` and `SinkAnnotation` records directly to GRHSIM.
The reader routes each pin from a single source to its sinks through their
common ancestor. Each endpoint must have a unique instance path. See
[the wiring example](wolvrix/docs/ingest/firrtl-effects.md#embedded-boringutils-wiring)
for supported targets and diagnostics.

Simulate an 8-bit accumulator built from two languages.
[Accumulator.fir](example/Accumulator.fir) defines the top module and a
register that holds the running total. It declares `Adder` as an external
module. [Adder.sv](example/Adder.sv) supplies the SystemVerilog implementation
that adds the current input to the register value.

Run the complete example from the GRHSIM checkout. If you used
[Nix](#13-build-with-nix-on-linux), stay in the development shell.
For a source installation, return to the checkout with `cd "$GRHSIM_HOME"`.

```sh
make example
```

### 2.1 Generate and build the model

The first part of `make example` runs these steps. You can also run them
individually to see what GRHSIM generates.

```sh
grhsim --cc --top-module Accumulator --Mdir build/example \
    example/Accumulator.fir example/Adder.sv
make -C build/example
```

`--cc` generates C++ for the hierarchy rooted at `--top-module`.
Passing both files together lets GRHSIM resolve the external `Adder`.
`--Mdir` selects the directory for the generated header, sources and
Makefile. The second command builds `libgrhsim_Accumulator.a`.

Use the source module name for `--top-module` even when the SystemVerilog
top has parameters or instantiates a FIRRTL module. For example, a top
named `ParamTop` with default parameters produces `grhsim_ParamTop.hpp`,
`GrhSIM_ParamTop` and `libgrhsim_ParamTop.a`. The same names appear in
`manifest.json`.

### 2.2 Link and run the testbench

The [C++ testbench](example/tb.cpp) includes `grhsim_Accumulator.hpp`,
constructs a `GrhSIM_Accumulator` and calls `dut.init()` once. Each tick
sets the inputs and evaluates both clock levels. The rising edge updates
the register, so the testbench reads `dut.total` after the second evaluation.

```cpp
dut.reset = reset;
dut.data = data;
dut.clock = false;
dut.eval();
dut.clock = true;
dut.eval();
```

These final steps of `make example` compile the testbench against the
generated header, link the model library and run the executable.

```sh
clang++ -std=c++20 -Ibuild/example example/tb.cpp \
    build/example/libgrhsim_Accumulator.a -o build/example/sim
./build/example/sim
```

### 2.3 Check the result

Compare the last four lines of output with the expected values.

```text
reset=1 data=0 total=0
reset=0 data=3 total=3
reset=0 data=7 total=10
reset=0 data=250 total=4
```

Reset clears the register. The next two rising edges add 3 and 7.
The last addition gives 260, which wraps to 4 in eight bits.
To try your own design, change the top name and source files, choose
a fresh `--Mdir` and [adapt the testbench](docs/model.md#link-a-c-testbench)
to your ports and clocking scheme.

## 3. User Guide

```sh
grhsim --help
grhsim-coverage --help
```

| Guide | What you'll find |
| --- | --- |
| [Build a model](docs/model.md) | File lists, [clocked assertions](docs/model.md#clocked-systemverilog-assertions), simulation threads, C++ testbench, snapshots |
| [Backdoor state access](docs/backdoor.md) | Find registers, read and write state, sample multiple signals, handle wide arrays |
| [Record waveforms](docs/waveform.md) | FST levels, signal filters, capture windows |
| [Measure coverage](docs/coverage.md) | Line, branch and FSM counters, [JSON for review](docs/coverage.md#review-uncovered-lines-in-json), HTML and annotated RTL |
| [Run XiangShan with DiffTest](docs/xiangshan.md) | FIRRTL + SV, [split SV](docs/xiangshan.md#xiangshan-systemverilog), CoreMark and checkpoints |
| [GRHSIM skill for AI agents](skills/grhsim/SKILL.md) | Generate, run and debug a model, review coverage |

## 4. Performance

### Current source vs. v0.5.0

On December 28, 2026, the development build reached **36.731 kHz at 16T**
on XiangShan Kunminghu V3 (`869d375d11`), **38.97% faster** than the
v0.5.0 source build on the same workload. These are not wheel results.

| Host threads | v0.5.0 (kHz) | Current source (kHz) | Throughput gain |
| --- | ---: | ---: | ---: |
| 1T | 5.353 | 5.717 | +6.79% |
| 8T | 25.949 | 29.021 | +11.84% |
| 16T | 26.432 | **36.731** | **+38.97%** |

Each run simulated one core executing two CoreMark iterations with NEMU
DiffTest and DRAMsim3. We used a Ryzen 9 7950X3D, Clang 22.1.8 and
2 MiB code pages, without PGO, BOLT or tracing. The current build also
requests large pages for model data by default. Moving from one CCD
(8T) to two (16T) increased throughput by **26.57%**, versus **1.86%**
for v0.5.0.

Starting from prepared FIRRTL, the 16T build took **9 min 12 s** without
tracing and **23 min 1 s** with FST support. Other builds ran concurrently;
these are observed times, not isolated build benchmarks.
See [timings, configuration and replay checks](docs/benchmarks.md#december-28-source-comparison).

### Historical comparison with Verilator and GSIM

The following results use an earlier XiangShan revision and should not
be used to calculate speedups for the current build.

The [v0.4.0 source build](docs/benchmarks.md#december-25-single-process-comparison)
reached **29.112 kHz** at 16 threads on XiangShan **Kunminghu V3**
(`002fcf7cce`), **5.08×** Verilator's rate.
We ran two iterations of CoreMark on one simulated core, using an AMD
Ryzen 9 7950X3D, Clang 22.1.8 and large pages, without PGO or BOLT.

#### Simulation speed

Each row compares one process at a time on the same physical cores.
Rates use the mean wall time of two runs, including startup, NEMU
DiffTest, DRAMsim3 and shutdown. We timed GRHSIM separately against
each 1T baseline. GSIM simulates with one thread.

| Threads | Baseline | GRHSIM (kHz) | Baseline (kHz) | GRHSIM speedup |
| --- | --- | ---: | ---: | ---: |
| 1T | GSIM `4ffac76` | **5.387** | 2.030 | **2.65×** |
| 1T | Verilator 5.054 | **5.388** | 0.693 | **7.77×** |
| 8T | Verilator 5.054 | **25.798** | 3.908 | **6.60×** |
| 16T | Verilator 5.054 | **29.112** | 5.726 | **5.08×** |

All seven binaries passed NEMU DiffTest and matched all 445,633 commit
records. GRHSIM and Verilator also matched all RTL counters. GSIM
reported one fewer guest cycle and 18 different link-credit values.

#### Build time from Chisel to `emu`

GRHSIM reads FIRRTL directly. Generating FIRRTL took **85.15 s** on
average, a **4.24×** speedup over generating split SystemVerilog for
Verilator (**360.88 s**, including **274.62 s** in `firtool`).

Each total adds the mean of two RTL generation runs to one clean
DiffTest build from RTL to the linked `emu` (`make -j22`). Threads are
simulation threads. Build speedup is Verilator time divided by GRHSIM time.

| Threads | GRHSIM (s) | Verilator 5.054 (s) | GRHSIM build speedup |
| --- | ---: | ---: | ---: |
| 1T | 439.47 | 789.01 | **1.80×** |
| 8T | 457.22 | 825.04 | **1.80×** |
| 16T | 463.46 | 827.12 | **1.78×** |

Starting from **prepared FIRRTL and DiffTest interfaces**, GRHSIM built
the 1T emulator in 354.32 s versus 996.97 s for GSIM `4ffac76`, a
**2.81×** speedup. This comparison excludes Chisel because GSIM requires
a separate elaboration for its DiffTest interface.

[Method, build breakdown and correctness](docs/benchmarks.md) ·
[Simulation and RTL-to-`emu` measurements](benchmarks/coremark-r22.csv) ·
[Earlier eight-process and PGO results](docs/benchmarks.md#december-23-eight-process-comparison)
