# GRHSIM

GRHSIM uses [Wolvrix](https://github.com/Wolf-Tungsten/wolvrix) to turn
mixed FIRRTL, SystemVerilog and Verilog designs into two-state C++20 models.

[Install](#install) ·
[Run the example](#run-a-mixed-language-example) ·
[Build a model](#generate-a-model-for-your-design) ·
[Waveform guide](docs/waveform.md) ·
[Coverage guide](docs/coverage.md) ·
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
`--trace-fst`, `--trace-match`, `--coverage` and `--snapshot`.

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

See the [waveform guide](docs/waveform.md) for signal levels, instance
filters, sampling windows and DiffTest examples.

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

### Inspect internal signals and coverage

The [coverage guide](docs/coverage.md) walks through the accumulator's
missing state, shows how to cover it and explains how to merge reports.
The [waveform guide](docs/waveform.md#try-the-accumulator) shows the same
run at each rising edge.

Run `make example-debug` in the GRHSIM checkout. It simulates the mixed
FIRRTL + SV accumulator, writes `build/debug/accumulator.fst`, exports
`coverage.dat` and `coverage.info` in the same directory, and prints
unvisited states and transitions. Open `build/debug/html/index.html`
offline or read `build/debug/annotated/Adder_annotated.sv`. See
[example/debug.cpp](example/debug.cpp) for the complete testbench.

The normal model keeps its original storage layout, scheduler and
`eval()` code. With debugging requested, GRHSIM reads the same inputs a
second time to generate a separate C++ observer. It reconstructs expressions
from input ports and retained model state. Only the observer owns scratch
values, edge history and counters. Debug generation takes extra time and
memory. For a large design start with a module and a few signal paths.

When tracing internal nets, the observer evaluates every reconstruction
block on the first sample. On later samples it can reuse a block's outputs
if all incoming values and retained state read by that block still match
the previous sample. This comparison runs only during waveform capture.
Reopening the waveform starts with a fresh sample.

| Generator option | What it selects |
| --- | --- |
| `--trace-fst` | Top ports and persistent state in the existing model waveform API |
| `--trace-level state-only` | Same as bare `--trace-fst` |
| `--trace-level default` | Add recoverable named nets except underscore-prefixed signals and scopes |
| `--trace-level all` | Include underscore-prefixed nets too. Both deep levels support repeated `--trace-match` filters |
| `--trace-match 'adder.*'` | Also reconstruct matching named nets and submodule ports under `Accumulator.nets.adder`. Repeat for multiple paths |
| `--trace-all` | Request all named internal signals. Includes FST support, as does `--trace-match` |
| `--debug-history` | Reconstruct discarded deterministic registers by stepping the observer from reset |
| `--coverage` | Enable all three coverage kinds in the observer |
| `--coverage-line`, `--coverage-branch`, `--coverage-fsm` | Select individual kinds, in any combination |
| `--coverage-module 'Core*'` | Limit automatic discovery to matching module definitions. Repeat to include more modules |
| `--fsm u_core.phase=0,1,2,3` | Specify the expected unsigned values for a 1–64 bit register. Repeat for other machines |

Paths start below the top module. Use dots between instances and quote
shell globs. A glob can match across hierarchy levels. A FIRRTL bundle
field in a flattened port name uses `__DOT__`. Deep tracing adds signals
to the ordinary FST, so a short time window is useful even with a filter.

```cpp
GrhSIM_Accumulator dut;
dut.init();
GrhSIM_Accumulator::Debug debug(dut);
debug.configure_waveform(true, "accumulator.fst");
for (std::uint64_t t = 0; t < 6; ++t) {
    dut.clock = t % 2;
    dut.reset = t < 2;
    dut.data = 3;
    debug.eval();             // Includes one dut.eval().
    debug.dump_waveform(t);   // Reconstruct only at requested sample times.
}
debug.configure_waveform(false);
debug.write_coverage("coverage.dat");
```

Use the [FST build flags](#record-an-fst-waveform) when tracing.
The observer offers only the methods for the options you requested.
For waveform-only runs without history, `dut.eval()` works directly. With coverage, call
`debug.eval()` on every step you want to measure. Collection starts
enabled. Use `debug.configure_coverage(false)` to pause, then
`debug.configure_coverage(true)` with the current inputs before the next
transition. `reset_coverage()` clears counters. After restoring a model
snapshot call `debug.resync()` before changing inputs. This cuts transition
history across the restore. Coverage stays separate from snapshots.
Keep the model alive for the observer's lifetime and use one waveform
owner per model.

#### Reconstruct discarded state

If a requested point depends on a register deleted during optimization,
regenerate with `--debug-history`. This option adds work to the observer
on **every** evaluation, including before the waveform window. Use
`debug.eval()` from initialization onward. The observer computes the
required register updates with the original input and pre-update values.
It checks for skipped steps. It cannot recover missed history from a
single snapshot of the optimized model. Random initialization, external
side effects and state-dependent clocks in a discarded register's update
can make reconstruction unavailable.

When `manifest.json` has `debug_history` set to true, pair a model
snapshot with `debug.transfer_history(write, false)` and use
`debug.transfer_history(read, true)` just after the matching model
restore. These callbacks use the same interface as the model snapshot.
The latter call also resynchronizes coverage. Use the same generated
model for both operations. DiffTest handles these calls automatically.

#### Read and merge coverage

The simulator writes raw GRHSIM counters. Generate the
[annotated listings and HTML report](docs/coverage.md#annotate-sv-and-generate-html)
after the run, without recompiling. The example uses `--annotate-all`
because its SV file has no misses.

```sh
grhsim-coverage --annotate build/debug/annotated --annotate-all \
    --html build/debug/html --expect-arc value=0,3 --expect-arc value=3,6 \
    --expect-arc value=6,9 build/debug/coverage.dat
grhsim-coverage --missing --expect-arc value=0,3 --expect-arc value=3,6 \
    --expect-arc value=6,9 --lcov build/debug/coverage.info build/debug/coverage.dat
grhsim-coverage --merge combined.tsv --lcov combined.info run1.tsv run2.tsv
```

Use reports from the same generated model. The reader checks site labels
and expected states before summing counts. The tab-separated columns are
`site`, `kind`, `source`, `arm`, `instance`, `from`, `to` and `hits`.
Source locations refer to the ingested SV or FIRRTL, with line and column.
LCOV includes lines and branch arms. The TSV also retains instance names,
state visits and observed transitions.

* Line coverage counts executable source sites. A line is covered if any
  site on it was hit in any instance. The report sums their hits. Branch
  arms are separate per site and instance, including SV `if`, `case` arms,
  conditional expressions and FIRRTL `when` and `mux`.
* Clocked statements use pre-update predicates on detected edges.
  A state-dependent edge detector also samples the settled boundary.
  Combinational conditions and FIRRTL dataflow are sampled once per
  completed evaluation. A half-cycle driver therefore takes two samples
  per cycle. These counts describe sampled paths, with no claims about
  intermediate delta cycles or glitches.
* State coverage uses post-evaluation visits. Automatic candidates come
  from SV enums and constant case labels, or FIRRTL registers compared
  with multiple constants. Check the inferred domain against your RTL.
  An explicit `--fsm` overrides that register's domain. A `-` in `to`
  means a declared state visit and `?` marks an unexpected state.
  Transitions count changes between consecutive samples. Specify
  `--expect-arc` for each legal change you want in the denominator.

Read `debug-unavailable.tsv` next to the generated model. It lists
requested points that could not be reconstructed, for example expressions
that require re-executing DPI or reading discarded state without a
retained equivalent. The observer never invokes DPI a second time.
Coverage reports carry these gaps as `unavailable-*` rows. The summary
flags incomplete coverage and excludes these rows from percentages.
`--missing` shows both unavailable and unhit points.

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
simulator. This release pins Wolvrix `9dfed1e821` and supports both mixed
FIRRTL + SV and split SystemVerilog inputs with the XiangShan revision below.

```sh
cd "$GRHSIM_HOME/.."
git clone --branch dev-kmhv2sting-grhsim https://github.com/OpenXiangShan/XiangShan.git
cd XiangShan
git checkout 0f51e933b8
export NOOP_HOME="$PWD"
make init
git submodule status difftest ready-to-run
mill -i --version
grhsim --fst-library
```

Check for DiffTest `6ab4b4c803` and `ready-to-run` `05f8ea68`.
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
DiffTest selects `GRHSIM_TRACE_LEVEL=default` for enabled FST builds.
Use `EMU_TRACE_ALL=1` to include underscore-prefixed internal nets or
`GRHSIM_TRACE_LEVEL=state-only` to skip waveform reconstruction. An
explicit level overrides `EMU_TRACE_ALL`. Set `EMU_TRACE=0` to omit FST.
The two deep levels honor `GRHSIM_TRACE_FLAGS="--trace-match PATH.*"`.
Reconstruction adds generation and compilation work even if no waveform
is captured. The sampling window and edge selection work at every level.

Waveform and snapshot recording stay idle until requested. In the same shell, capture four cycles
without rebuilding the emulator.

```sh
./build/emu -i "$image" --diff "$ref" -b 10000 -e 10003 \
    --dump-wave --wave-path="$PWD/build/coremark.fst"
```

`--dump-wave` samples after each falling edge from cycle 10,000 through
10,003 inclusive. Open `build/coremark.fst` in GTKWave or another FST
viewer. Use `--dump-wave-full` to capture both edges. Keep the window
short to limit file size.

### Measure a XiangShan module

Use a DiffTest checkout with GRHSIM coverage support. For the mixed
input, build the observer for one instruction MMIO entry and run
CoreMark with a four-cycle waveform window.

```sh
entry=cpu.l_soc.core_with_l2.core.frontend.inner.instrUncache.entries_0
make -j8 emu GRHSIM=1 WITH_CHISELDB=0 WITH_CONSTANTIN=0 EMU_TRACE=fst EMU_COVERAGE=1 \
    GRHSIM_COVERAGE_FLAGS="--coverage --coverage-module InstrMMIOEntry --fsm $entry.state=0,1,2,3" \
    GRHSIM_TRACE_FLAGS="--trace-match $entry.*"
GRHSIM_COVERAGE_PATH="$PWD/build/coverage.dat" ./build/emu -i "$image" --diff "$ref" \
    -b 10000 -e 10003 --dump-wave-full --wave-path="$PWD/build/coremark.fst" --dump-coverage
grhsim-coverage --annotate build/annotated --html build/coverage-html build/coverage.dat
```

Open `build/coverage-html/index.html`. The HTML report shows the original
FIRRTL or SV locations. Text listings are generated for SV and Verilog.

For split SV, add `CHISEL_TARGET=systemverilog`, use
`bosc_InstrMMIOEntry` and replace `inner.instrUncache` with
`inner_instrUncache` in the path. DiffTest collects coverage across
the run only when `--dump-coverage` is supplied. The waveform window
controls only FST sampling. Give each concurrent run a different
`GRHSIM_COVERAGE_PATH` or let DiffTest choose a per-process file.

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

**Both GRHSIM inputs matched Verilator 5.026 and 5.054 on this workload.**
In the **FIRRTL + SV** build, the main XiangShan design is in FIRRTL and
the surrounding modules are in SystemVerilog and Verilog. The
**SystemVerilog** build uses XiangShan's split RTL directly.

Separate trace runs covered the baseline, PGO and PGO + BOLT binaries
for each simulator and input. Across the 12 GRHSIM and Verilator binaries,
all 493,499 DiffTest commit records matched byte for byte. We also checked
all 27,159 RTL counter reports, the three timer reads (18, 157 and 2,672)
and the DRAMsim3 reports. Random initialization was disabled. GRHSIM did
not import initial values from Verilator.

**GSIM diverged on the first timer read.** GSIM `4ffac766` omitted XiangShan's
RTC clock divider (÷100). The first `mtime` read returned 2,082 in GSIM
and 18 in both GRHSIM and Verilator.

| Simulator | Commit trace vs. Verilator | Commit records | Instructions | Guest cycles | Guest time (ms) |
| --- | --- | ---: | ---: | ---: | ---: |
| Verilator 5.026 (SV) | Reference | 493,499 | 663,692 | 302,645 | 2,515 |
| Verilator 5.054 (SV) | **Exact match** | 493,499 | 663,692 | 302,645 | 2,515 |
| GRHSIM (SystemVerilog) | **Exact match** | 493,499 | 663,692 | 302,645 | 2,515 |
| GRHSIM (FIRRTL + SV) | **Exact match** | 493,499 | 663,692 | 302,645 | 2,515 |
| GSIM (FIRRTL) | **Mismatch** | 493,554 | 663,764 | 302,785 | 251,417 |

All five configurations used the same single-core Kunminghu V2, passed NEMU
DiffTest, reached `HIT GOOD TRAP` and reported identical CoreMark CRCs.

### Simulation performance with eight concurrent processes

**Why eight processes?** During daily RTL development, several developers
may run simulations at the same time on a shared machine. In batch
regressions, a single team may run many independent tests in parallel.
To model resource contention in both settings, we ran one single-threaded
CoreMark simulation on each of the eight physical cores of the Ryzen 9
7950X3D's 96 MiB L3 CCD. The reported per-process rates reflect eight
simulations sharing the L3 cache and memory bandwidth.

Choose a configuration based on how often you rebuild the simulator.

- **Daily RTL iteration — large pages.** Use the baseline executable with
  large pages enabled. This avoids profile collection and a second build
  after each RTL change. On CoreMark, GRHSIM reached **1.89×** GSIM's
  rate with FIRRTL + SV and **4.05×** Verilator 5.054's rate on the same SV input.
- **Batch regression — PGO + large pages + BOLT.** When many tests share
  one executable, you can spread the cost of PGO training, recompilation,
  branch profiling and BOLT optimization across the suite. On CoreMark,
  GRHSIM reached **1.55×** GSIM's rate with FIRRTL + SV and **2.12×**
  Verilator 5.054's rate on the same SV input.

Speedups use unrounded rates from the same column.
The table reports **kHz per process** and excludes build, profiling and
page warm-up time. The profiles came from CoreMark, so gains on other
regression workloads may differ.

| Simulator (input) | Baseline | **Large pages** | PGO | PGO + large pages | **PGO + large pages + BOLT** |
| --- | ---: | ---: | ---: | ---: | ---: |
| GRHSIM (FIRRTL + SV) | 5.655 | **5.851** | 7.804 | 8.097 | **8.249** |
| GRHSIM (SV) | 4.571 | **4.715** | 5.848 | 6.054 | **6.144** |
| GSIM (FIRRTL) | 2.974 | **3.102** | 5.041 | 5.259 | **5.337** |
| Verilator 5.026 (SV) | 0.992 | **1.008** | 2.216 | 2.274 | **2.567** |
| Verilator 5.054 (SV) | 1.145 | **1.163** | 2.691 | 2.751 | **2.895** |

Each cell gives the mean per-process throughput for two batches
of eight concurrent, single-threaded processes. Each batch used the time
from the first worker's start to the last worker's finish. We divided total
guest cycles by this time and by eight, then averaged the two batch rates.
Multiply by eight for aggregate throughput. The [raw results](benchmarks/coremark.csv)
also give each worker's own rate and their arithmetic mean (`mean_worker_khz`).

We used XiangShan `684c8f07ad` DefaultConfig inputs, DRAMsim3 `1d2a9bf`
with `XiangShan.ini`, and the two-iteration CoreMark image and NEMU
reference from ready-to-run `05f8ea68`. We remeasured both GRHSIM rows
with Wolvrix `d0c80b49b9` and DiffTest `6b0f59ac53`. The current Wolvrix
pin (`9dfed1e821`) generated byte-identical models for both inputs, so we
retained those measurements. The GSIM and
Verilator rows retain the earlier measurements with DiffTest `c1fa87798d`.
GRHSIM included the default FST observer with coverage disabled. No run
captured waveforms, snapshots or commit traces during timing.

We built and validated all 15 executables with Clang 22.1.2 and LLVM tools
before timing. Each row used its own CoreMark PGO profile. Baseline and
large-page runs shared one binary. PGO and PGO with large pages shared a
second. BOLT reordered the PGO binary using a separate branch profile.
Large-page runs warmed the executable mappings before the timed interval.
We checked file-backed huge-page coverage in every worker at 1, 5 and
10 seconds. The CSV records coverage in KiB and warm-up time in nanoseconds.

We pinned the eight workers to CPUs 0–7 with their SMT siblings (16–23)
offline. We ran one batch at a time. The GRHSIM rerun kept the relative
order of its ten configurations in each of the two original rounds.

### Historical build time and peak memory

These earlier measurements used different simulator revisions and build
settings from the performance matrix above. Each cell reports one
measurement on the same host. Generation starts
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
