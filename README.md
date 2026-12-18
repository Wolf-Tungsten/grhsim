# GRHSIM

GRHSIM uses [Wolvrix](https://github.com/Wolf-Tungsten/wolvrix) to turn
mixed FIRRTL, SystemVerilog and Verilog designs into two-state C++20 models.

[Install](#install) ·
[Run the example](#run-a-mixed-language-example) ·
[Build a model](#generate-a-model-for-your-design) ·
[Record a waveform](#record-an-fst-waveform) ·
[Simulate XiangShan](#run-xiangshan-with-difftest) ·
[XiangShan SystemVerilog](#xiangshan-systemverilog) ·
[Compare CoreMark results](#xiangshan-coremark-results)

## TODO

- [x] [Capture waveforms](#record-a-cycle-window) and [save and restore snapshots](#save-and-resume-coremark) in DiffTest.
- [ ] Support multithreaded simulation.

## Install

The standalone example needs a C++20 compiler, CMake 3.26 or newer,
Python 3.9 or newer and the development libraries below. We tested
x86-64 Ubuntu 24.04 LTS with Clang 22.1.2, CMake 3.28.3 and Python 3.12.3.
XiangShan has [additional dependencies](#run-xiangshan-with-difftest).

### 1. Install the build dependencies

```sh
sudo apt update
sudo apt install -y bash git ca-certificates build-essential cmake ninja-build pkg-config clang \
    python3 python3-venv python3-pip python3-dev zlib1g-dev libhwloc-dev
```

GRHSIM uses `clang` and `clang++` by default. To use a separate LLVM
installation, put its `bin` directory first on `PATH` before running the
installer. Use the same toolchain when compiling generated models.

### 2. Build GRHSIM in the checkout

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

### 3. Put the launcher on PATH

Run these commands from the GRHSIM checkout. Check that `command -v`
points to this checkout's `bin/grhsim` and that the help lists
`--trace-fst` and `--snapshot`.

```sh
export GRHSIM_HOME="$PWD"
export PATH="$GRHSIM_HOME/bin:$PATH"
command -v grhsim
grhsim --version
grhsim --help
```

The launcher selects its own Python environment. Keep `bin/`, `build/`
and `wolvrix/` together. For new shells, repeat the exports or put them
in your shell profile with the absolute checkout path in `GRHSIM_HOME`.
After updating the checkout, rerun `./install.sh` to rebuild its dependencies.

## Run a mixed-language example

From the checkout, generate the model, build its static library, link the
C++ testbench and run it in one step.

```sh
cd "$GRHSIM_HOME"
make example
```

The [FIRRTL accumulator](example/Accumulator.fir) declares an external
module named `Adder`. [Adder.sv](example/Adder.sv) implements it in
SystemVerilog. The [C++ testbench](example/tb.cpp) resets the accumulator
and clocks in three values. The last addition wraps the 8-bit total to 4.

```text
reset=1 data=0 total=0
reset=0 data=3 total=3
reset=0 data=7 total=10
reset=0 data=250 total=4
```

The executable is `build/example/sim`. Run it again directly to repeat
the simulation without regenerating the model.

## Generate a model for your design

The following steps use the same example in a separate output directory.
For your design, replace `Accumulator` with the top-level module name and
pass the sources for the top and all external modules together.

```sh
grhsim --cc --top-module Accumulator --Mdir build/model \
    example/Accumulator.fir example/Adder.sv
make -C build/model -j4
```

GRHSIM emits C++ by default, so `--cc` is optional. Use a dedicated
`--Mdir` for each top and build configuration. The default is `obj_dir`.
The generator writes the public header, C++ sources, `manifest.json`
and a Makefile. Running Make builds the static library.

| For a top named `Accumulator` | Use in your testbench |
| --- | --- |
| `grhsim_Accumulator.hpp` | Include this header and add the model directory to the include path. |
| `GrhSIM_Accumulator` | Construct the model and call `init()` once. |
| `libgrhsim_Accumulator.a` | Link this archive after the testbench objects. |

The testbench drives the input ports, including reset and clock. For the
accumulator, set `dut.data` and `dut.reset`, drive `dut.clock` low and call
`dut.eval()`. Drive the clock high, call `dut.eval()` again and read
`dut.total`.

### Use a file list

For a larger design, put the source paths and input options in a text
file. This produces the same model from a list in `build/`.

```sh
printf '%s\n' ../example/Accumulator.fir ../example/Adder.sv > build/sources.f
grhsim --top-module Accumulator --Mdir build/from-list -F build/sources.f
```

| Input option | Meaning |
| --- | --- |
| `.fir`, `.firrtl`, `.sv`, `.v` | Mix FIRRTL, SystemVerilog and Verilog sources in one invocation. |
| `-F list.f` | Resolve entries relative to the directory containing the list. |
| `-f list.f` | Resolve entries relative to the working directory. |
| `-I dir` or `+incdir+dir` | Search for includes, modules and FIRRTL resources. |
| `-D NAME=VALUE` or `+define+NAME=VALUE` | Define a preprocessor macro. |
| `-y dir` or `-v file` | Search a library directory or load a library file. |

### Link a C++ testbench

Save this as `run.mk` in the checkout, keeping the tabs before each
command. Change `TOP`, `MODEL` and `TB` to use your own design.

```makefile
TOP ?= Accumulator
MODEL ?= build/model
TB ?= example/tb.cpp

.PHONY: run
run:
	$(MAKE) -C "$(MODEL)"
	clang++ -std=c++20 $(CPPFLAGS) -I"$(MODEL)" "$(TB)" "$(MODEL)/libgrhsim_$(TOP).a" \
	    $(LDLIBS) -o "$(MODEL)/sim"
	"$(MODEL)/sim"
```

Build and run the testbench with either of the two generated models.

```sh
make -f run.mk -j4
make -f run.mk -j4 MODEL=build/from-list
```

### Record an FST waveform

Generate with `--trace-fst` to make tracing available. The testbench
chooses when to open the file and which evaluations to record. Save this
short testbench as `trace.cpp` alongside `run.mk`.

```cpp
#include "grhsim_Accumulator.hpp"

int main() {
    GrhSIM_Accumulator dut;
    dut.init();
    dut.configure_waveform(true, "build/accumulator.fst");
    for (unsigned t = 0; t < 4; ++t) {
        dut.reset = t < 2;
        dut.data = 3;
        dut.clock = t % 2;
        dut.eval();
        dut.dump_waveform(t);
    }
    dut.configure_waveform(false);
    return dut.total == 3 ? 0 : 1;
}
```

```sh
grhsim --trace-fst --top-module Accumulator --Mdir build/trace \
    example/Accumulator.fir example/Adder.sv
make -f run.mk -j4 MODEL=build/trace TB=trace.cpp \
    CPPFLAGS="-I$(grhsim --fst-include)" LDLIBS="$(grhsim --fst-library) -lz"
```

Open `build/accumulator.fst` in an FST viewer. Each call to
`dump_waveform(t)` samples the evaluated model at time `t` in nanoseconds.
The first rising edge resets the total and the second sets it to 3.

For standalone checkpoints, add `--snapshot` to generate
`save_snapshot(write)` and `load_snapshot(read)`. The public header
defines the callback signatures.
For whole-system checkpoints, use the [DiffTest commands](#save-and-resume-coremark).

## Run XiangShan with DiffTest

This walkthrough builds a single-core XiangShan emulator and runs the
two-iteration CoreMark image against NEMU. The XiangShan checkout supplies
both the image and the NEMU shared library. Keep the GRHSIM environment
from [Install](#install) active throughout.

### 1. Prepare the toolchain

We used Clang 22.1.2, JDK 17 and Mill 0.12.3. On x86-64 Ubuntu 24.04,
install the extra packages and select JDK 17.

```sh
sudo apt install -y openjdk-17-jdk-headless curl time libzstd-dev
export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
export PATH="$JAVA_HOME/bin:$PATH"
```

If you already have a Mill launcher that reads `.mill-version`, skip this
step. Otherwise, install the pinned Mill executable inside the GRHSIM
build directory and add it to your shell's search path.

```sh
mkdir -p "$GRHSIM_HOME/build/tools"
curl -fL https://repo.maven.apache.org/maven2/com/lihaoyi/mill-dist/0.12.3/mill-dist-0.12.3.jar \
    -o "$GRHSIM_HOME/build/tools/mill"
chmod +x "$GRHSIM_HOME/build/tools/mill"
export PATH="$GRHSIM_HOME/build/tools:$PATH"
```

### 2. Check out XiangShan and its matching submodules

Use a fresh directory to avoid reusing RTL or object files from another
simulator. GRHSIM `f25236971e` pins Wolvrix `1614f78e46` and supports
both mixed FIRRTL + SV and split SystemVerilog inputs with the XiangShan
revision below.

```sh
cd "$GRHSIM_HOME/.."
git clone --branch dev-kmhv2sting-grhsim https://github.com/OpenXiangShan/XiangShan.git
cd XiangShan
git checkout 696ed64e66
export NOOP_HOME="$PWD"
make init
git submodule status difftest ready-to-run
mill -i --version
grhsim --fst-library
```

Check for DiffTest `9d4b0008bb` and `ready-to-run` `05f8ea68`.
Keep these revisions together so the emulator and NEMU agree on the
checkpoint interface. Run the remaining commands from `$NOOP_HOME`.

### 3. Build the emulator

In this walkthrough, the C++ generator used about 77 GiB of peak
resident memory. Use `-j4` in place of `-j8` to reduce memory use during
the subsequent compilation. The model runs on one thread.

```sh
make -j8 emu GRHSIM=1 WITH_CHISELDB=0 WITH_CONSTANTIN=0
```

The first build downloads Scala dependencies and generates
`build/rtl/SimTop.fir`. GRHSIM combines this FIRRTL design with the
surrounding SystemVerilog and Verilog modules to generate C++. The build
then compiles the model and DiffTest into `build/emu`. To stop after C++
generation, replace `emu` with `emu-mk`.
The model is in `build/grhsim-compile/model/`.

#### XiangShan SystemVerilog

GRHSIM can also compile the split SystemVerilog files from XiangShan's
`sim-verilog` target directly, preserving all 47 immediate assertions in
the single-core `DefaultConfig` design. Use a fresh build directory when
switching inputs. To select SystemVerilog, run the following build command.

```sh
make -j8 emu GRHSIM=1 CHISEL_TARGET=systemverilog WITH_CHISELDB=0 WITH_CONSTANTIN=0
```

The same CoreMark, waveform and snapshot commands below work with both
inputs. Omit `CHISEL_TARGET` to use the mixed FIRRTL + SV input.

### 4. Run CoreMark

```sh
image=ready-to-run/coremark-2-iteration.bin
ref=ready-to-run/riscv64-nemu-interpreter-so
./build/emu -i "$image" --diff "$ref" -b 0 -e 0
```

Look for `Difftest enabled.` and `HIT GOOD TRAP at pc = 0x80001ca0`.
Our run completed 663,692 instructions in 301,713 guest cycles.
`-b` and `-e` set the logging window. To stop early during debugging,
add `-C 20000` for a 20,000-cycle limit.

This example uses the default memory model and no PGO. The
[comparison below](#xiangshan-coremark-results) used DRAMsim3, so guest
cycle counts can differ. To use DRAMsim3, export `DRAMSIM3_HOME` pointing
to a built DRAMsim3 checkout and add `WITH_DRAMSIM3=1` to the build.

### Record a cycle window

The standard GRHSIM emulator includes waveform and snapshot support.
Both stay idle until requested. In the same shell, capture four cycles
without rebuilding the emulator.

```sh
./build/emu -i "$image" --diff "$ref" -b 10000 -e 10003 \
    --dump-wave --wave-path="$PWD/build/coremark.fst"
```

`--dump-wave` samples after each falling edge from cycle 10,000 through
10,003 inclusive. Open `build/coremark.fst` in GTKWave or another FST
viewer. Use `--dump-wave-full` to capture both edges. Keep the window
short to limit file size.

### Save and resume CoreMark

For the default RAM size, snapshots require Linux headers and a running
kernel with `PAGEMAP_SCAN` support.

Save one checkpoint at guest tick 150,000 and let CoreMark finish.
Then resume from that file and capture both clock edges around cycle
160,000 in a new trace.

```sh
GRHSIM_SNAPSHOT_CYCLE=150000 GRHSIM_SNAPSHOT_PATH="$PWD/build/guest.snapshot" \
    ./build/emu -i "$image" --diff "$ref" -b 0 -e 0 --enable-snapshot

./build/emu -i "$image" --diff "$ref" --load-snapshot="$PWD/build/guest.snapshot" \
    --dump-wave-full -b 160000 -e 160003 --wave-path="$PWD/build/after.fst"
```

Restore only trusted snapshots with the same executable, image, NEMU
library and memory configuration. Both runs should reach `HIT GOOD TRAP`
with matching final instruction and cycle counts. See
`$NOOP_HOME/difftest/docs/test.md` for supported configurations.

## XiangShan CoreMark results

GRHSIM is a high-performance **single-threaded simulator**.
Multithreaded simulation is in development.

### Functional comparison

**GRHSIM matched Verilator exactly with both input formats.**
In the **FIRRTL + SV** build, the main XiangShan design is in FIRRTL and
the surrounding modules are in SystemVerilog and Verilog. The
**SystemVerilog** build uses XiangShan's split RTL directly.

In separate runs with commit tracing enabled, all 493,499 DiffTest records
from each GRHSIM build matched Verilator byte for byte, with and without
LLVM PGO.

**GSIM diverged on the first timer read.** GSIM `4ffac766` omitted XiangShan's
RTC clock divider (÷100). The first `mtime` read returned 2,082 in GSIM
and 18 in both GRHSIM and Verilator.

| Simulator | Commit trace vs. Verilator | Commit records | Instructions | Guest cycles | Guest time (ms) |
| --- | --- | ---: | ---: | ---: | ---: |
| Verilator (SystemVerilog) | Reference | 493,499 | 663,692 | 302,645 | 2,515 |
| GRHSIM (SystemVerilog) | **Exact match** | 493,499 | 663,692 | 302,645 | 2,515 |
| GRHSIM (FIRRTL + SV) | **Exact match** | 493,499 | 663,692 | 302,645 | 2,515 |
| GSIM (FIRRTL) | **Mismatch** | 493,554 | 663,764 | 302,785 | 251,417 |

All four configurations used the same single-core Kunminghu V2, passed NEMU
DiffTest, reached `HIT GOOD TRAP` and reported identical CoreMark CRCs.

### Simulation performance with eight concurrent processes

Without LLVM PGO, GRHSIM ran at **3.998×** Verilator's per-process rate
on the same [SystemVerilog](#xiangshan-systemverilog) input. Relative to
GSIM, GRHSIM's per-process rate was **1.821×** with FIRRTL + SV and
**1.513×** with SystemVerilog.

| Simulator | Input | LLVM PGO | Per process (kHz) | Aggregate (kHz) | Batch wall time (s) |
| --- | --- | --- | ---: | ---: | ---: |
| GRHSIM | FIRRTL + SV | Off | **5.411** | **43.096** | 56.18 |
| GRHSIM | SystemVerilog | Off | **4.497** | **35.808** | 67.62 |
| GSIM | FIRRTL | Off | 2.971 | 23.477 | 103.18 |
| Verilator | SystemVerilog | Off | 1.125 | 8.951 | 270.49 |
| GRHSIM | FIRRTL + SV | On | **7.371** | **57.282** | 42.27 |
| GRHSIM | SystemVerilog | On | **5.663** | **44.291** | 54.66 |
| GSIM | FIRRTL | On | 4.912 | 38.938 | 62.21 |
| Verilator | SystemVerilog | On | 2.556 | 20.328 | 119.10 |

**GRHSIM speedup in aggregate throughput across all eight processes**

| GRHSIM input | Baseline | Without PGO | With PGO |
| --- | --- | ---: | ---: |
| SystemVerilog | Verilator (SystemVerilog) | **4.000×** | **2.179×** |
| FIRRTL + SV | GSIM (FIRRTL) | **1.836×** | **1.471×** |
| SystemVerilog | GSIM (FIRRTL) | **1.525×** | **1.137×** |

Each batch ran eight independent single-threaded processes, one per
physical core on the 96 MiB V-Cache CCD of a Ryzen 9 7950X3D. Each process
ran the full two-iteration CoreMark image with NEMU and DRAMsim3. Each
PGO build used its own CoreMark profile. Commit tracing was off throughout
timing. GRHSIM's waveform and snapshot support stayed idle.

For each PGO setting, we interleaved three batches per GRHSIM input with
seven GSIM batches, then ran three Verilator batches on the same cores.
The rates and times are medians across batches. Within a batch, the per-process
rate is the median of the eight workers' rates. Aggregate throughput uses
the total guest cycles divided by host wall time from the first start to
the last finish. Speedups use unrounded rates.

### Build time and peak memory

Each cell reports one measurement on the same host. Generation starts
from existing RTL. Clean `emu` builds used Clang 22.1.2 with `-j28` and
include DiffTest and linking. Peak memory covers the entire stage's
cgroup, including file cache. Training time is listed separately.

#### SystemVerilog

GRHSIM took longer to build and used more peak memory than Verilator
on the same split SystemVerilog input.

| Stage | GRHSIM time | Verilator time | GRHSIM peak | Verilator peak |
| --- | ---: | ---: | ---: | ---: |
| Generate C++ | 199.68 s | 174.49 s | 14.20 GiB | 9.75 GiB |
| Build `emu` without PGO | 333.00 s | 108.74 s | 20.29 GiB | 12.66 GiB |
| Build instrumented `emu` | 336.66 s | 116.39 s | 20.08 GiB | 12.68 GiB |
| Build final PGO `emu` | 353.13 s | 121.89 s | 19.92 GiB | 12.57 GiB |

CoreMark training took 90.14 s for GRHSIM and 335.81 s for Verilator.
The clean GRHSIM rebuild reproduced the timed model's generated files
and PGO profile byte for byte. Verilator 5.051 devel (`daf582661`) used
DiffTest's default single-threaded mode with SLP vectorization disabled.

#### GRHSIM (FIRRTL + SV) vs. GSIM (FIRRTL)

Compared with GSIM, GRHSIM used **36.5% less peak memory** to generate C++.
It reduced `emu` build time by **47.8%** without PGO and **76.5%** for
the final PGO build.

| Stage | GRHSIM time | GSIM time | GRHSIM peak | GSIM peak |
| --- | ---: | ---: | ---: | ---: |
| Generate C++ | 420.94 s | 436.66 s | 57.38 GiB | 90.36 GiB |
| Build `emu` without PGO | 77.38 s | 148.16 s | 2.35 GiB | 7.24 GiB |
| Build instrumented `emu` | 83.01 s | 169.69 s | 2.53 GiB | 7.84 GiB |
| Build final PGO `emu` | 75.27 s | 320.29 s | 2.34 GiB | 7.97 GiB |

CoreMark training for these earlier clean builds took 75.91 s for GRHSIM
and 128.09 s for GSIM.
