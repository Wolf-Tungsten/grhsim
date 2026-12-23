# GRHSIM

GRHSIM uses [Wolvrix](https://github.com/Wolf-Tungsten/wolvrix) to turn
mixed FIRRTL, SystemVerilog and Verilog designs into two-state C++20 models.

[1. Install](#1-install) · [2. Quick start](#2-quick-start) · [3. User Guide](#3-user-guide) · [4. Performance](#4-performance)

## 1. Install

### 1.1 Install a prebuilt wheel

Download a wheel from [GitHub Releases](https://github.com/Wolf-Tungsten/grhsim/releases/latest)
or install v0.2.0 directly in a CPython 3.10 environment on x86-64 Linux
with glibc 2.35 or newer. We test on Ubuntu 22.04 with Clang 22.1.8,
GNU Make and `zlib1g-dev`.

```sh
python3 -m pip install https://github.com/Wolf-Tungsten/grhsim/releases/download/v0.2.0/grhsim-0.2.0-cp310-cp310-manylinux_2_35_x86_64.whl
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
    python3 python3-venv python3-pip python3-dev zlib1g-dev libhwloc-dev
```

GRHSIM uses `clang` and `clang++` by default. To use a separate LLVM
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

## 2. Quick start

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

Run the complete example from the checkout.

```sh
cd "$GRHSIM_HOME"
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
| [Build a model](docs/model.md) | File lists, C++ testbench, [read and write internal state](docs/model.md#read-and-write-internal-state), snapshots |
| [Record waveforms](docs/waveform.md) | FST levels, signal filters, capture windows |
| [Measure coverage](docs/coverage.md) | Line, branch and FSM counters, [JSON for review](docs/coverage.md#review-uncovered-lines-in-json), HTML and annotated RTL |
| [Run XiangShan with DiffTest](docs/xiangshan.md) | FIRRTL + SV, [split SV](docs/xiangshan.md#xiangshan-systemverilog), CoreMark and checkpoints |
| [GRHSIM skill for AI agents](skills/grhsim/SKILL.md) | Generate, run and debug a model, review coverage |

## 4. Performance

The table shows XiangShan CoreMark throughput in **kHz per process**,
averaged over two batches of eight concurrent single-threaded simulations.
Sharing one Ryzen 9 7950X3D CCD models both developers competing for
compute resources and independent tests running in a batch regression.

| Simulator (input) | Baseline | **Large pages** | PGO | PGO + large pages | **PGO + large pages + BOLT** |
| --- | ---: | ---: | ---: | ---: | ---: |
| GRHSIM (FIRRTL + SV) | 5.655 | **5.851** | 7.804 | 8.097 | **8.249** |
| GRHSIM (SV) | 4.571 | **4.715** | 5.848 | 6.054 | **6.144** |
| GSIM (FIRRTL) | 2.974 | **3.102** | 5.041 | 5.259 | **5.337** |
| Verilator 5.026 (SV) | 0.992 | **1.008** | 2.216 | 2.274 | **2.567** |
| Verilator 5.054 (SV) | 1.145 | **1.163** | 2.691 | 2.751 | **2.895** |

- **Daily RTL iteration — large pages.** Use the baseline executable with
  large pages enabled. This avoids profile collection and a second build
  after each RTL change. On CoreMark, GRHSIM reached **1.89×** GSIM's
  rate with FIRRTL + SV and **4.05×** Verilator 5.054's rate on the same SV input.
- **Batch regression — PGO + large pages + BOLT.** When many tests share
  one executable, you can spread the cost of PGO training, recompilation,
  branch profiling and BOLT optimization across the suite. On CoreMark,
  GRHSIM reached **1.55×** GSIM's rate with FIRRTL + SV and **2.12×**
  Verilator 5.054's rate on the same SV input.

Speedups use unrounded rates. Timing excludes builds, profiling and
page warm-up. Profiles came from CoreMark. Both GRHSIM inputs matched
Verilator's commit trace. GSIM diverged on the first timer read.

[Correctness checks and measurement details](docs/benchmarks.md) ·
[Raw results](benchmarks/coremark.csv) ·
[Historical build time and memory](docs/benchmarks.md#historical-build-time-and-peak-memory)
