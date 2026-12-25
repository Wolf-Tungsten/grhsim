# Run XiangShan with DiffTest

This walkthrough builds a single-core XiangShan emulator and runs the
two-iteration CoreMark image against NEMU. The XiangShan checkout supplies
both the image and the NEMU shared library. Keep the GRHSIM environment
from [Install](../README.md#1-install) active throughout. For the
[Kunminghu V3 benchmark](benchmarks.md), use the
[V3 checkout and build instructions](#kunminghu-v3-firrtl) instead of
the V2 revisions below.

## 1. Prepare the toolchain

We used Clang 22.1.2, JDK 17 and Mill 0.12.3. On x86-64 Ubuntu 24.04,
install the extra packages and select JDK 17.

```sh
sudo apt install -y openjdk-17-jdk-headless curl time zlib1g-dev libzstd-dev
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

## 2. Check out XiangShan and its matching submodules

Use a fresh directory to avoid reusing RTL or object files from another
simulator. The Kunminghu V2 example supports both mixed FIRRTL + SV and
split SystemVerilog inputs.

```sh
cd "$GRHSIM_HOME/.."
git clone --branch dev-kmhv2sting-grhsim https://github.com/OpenXiangShan/XiangShan.git
cd XiangShan
git checkout eaa88064bf
export NOOP_HOME="$PWD"
make init
git submodule status difftest ready-to-run
mill -i --version
grhsim --cflags
grhsim --ldflags
```

Check for DiffTest `bb58135d6c` and `ready-to-run` `05f8ea68`.
Keep these revisions together so the emulator and NEMU agree on the
checkpoint interface. Run the remaining commands from `$NOOP_HOME`.

## 3. Build the emulator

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

### Kunminghu V3 FIRRTL

The v0.4.0 benchmark uses XiangShan `002fcf7cce` on `kunminghu-v3`
with Clang 22.1.8 and Mill 0.12.17. Its bundled DiffTest `b9b1636a9`
supports GRHSIM directly. Use a fresh checkout with the pinned
`ready-to-run` revision `ace0e3f05`.

```sh
git clone --branch kunminghu-v3 https://github.com/OpenXiangShan/XiangShan.git XiangShan-v3
cd XiangShan-v3
git checkout 002fcf7cce
export NOOP_HOME="$PWD"
make init
make -j8 emu GRHSIM=1 CHISEL_TARGET=chirrtl GRHSIM_FIRRTL_LAYERS=Verification.Assert \
    WITH_CHISELDB=0 WITH_CONSTANTIN=0 EMU_TRACE=0
```

Set `CHISEL_TARGET=chirrtl` explicitly: the V3 top-level `emu` target
otherwise generates SystemVerilog. This example builds a single-thread
model with the default memory backend. For the [benchmark](benchmarks.md),
we enabled DRAMsim3 and used `EMU_THREADS=8` or `EMU_THREADS=16` with
`GRHSIM_THREADS_DPI=all` for multithreaded runs. Only enable parallel
DPI calls when the host code supports them. See [Run CoreMark](#4-run-coremark)
for the run command.

For Kunminghu V3 FIRRTL containing `Verification` and `Verification.Assert`
blocks, pass `--firrtl-layer Verification.Assert` to GRHSIM to include
both the assertions and the parent layer's performance counters. Repeat
`--firrtl-layer` for additional paths. The DiffTest adapter with layer
support accepts the same paths as a space-separated list in
`GRHSIM_FIRRTL_LAYERS`. Leave it unset for designs without layers.

### Kunminghu V3 with a layered DiffTest Gateway

The following workaround is specific to older revisions of XiangShan
PR #7260, not the V3 checkout above. The PR puts the DiffTest Gateway
and performance logging in separate layers. Its `SimTop` requires
`Verification.DiffTest`. Use
`--firrtl-layer 'Verification.*'` on the CLI or
`GRHSIM_FIRRTL_LAYERS='Verification.*'` through DiffTest to include the
whole declared verification tree. Exact layer paths still select only the
named layers and their ancestors.

Keep the PR's pinned DiffTest submodule for Scala elaboration. Its Makefile
lacks the GRHSIM backend, so use a second DiffTest checkout at `c161b6ee1`
for the C++ host. Run the following in a dedicated XiangShan checkout
after `make init` with Mill 0.12.17 and the release environment active.

```sh
export GRHSIM_DIFFTEST=/absolute/path/to/grhsim-capable/difftest
make -j8 -f "$GRHSIM_HOME/example/xiangshan.mk" emu VERIFICATION_LAYERS=1
```

At `49c486b196`, `VERIFICATION_LAYERS=1` enables layered elaboration.
At `9e3834e96f`, XiangShan selects layers automatically for a debug build
with XMR and a compatible Gateway. The upstream switch has no effect there.
The example regenerates FIRRTL and matching DPI sources for each `emu`
build. Use `from-firrtl` to reuse a matching input pair and change only
the GRHSIM layer selection. For example, to run DiffTest with assertions
and omit the RTL performance dump, rebuild with

```sh
make -j8 -f "$GRHSIM_HOME/example/xiangshan.mk" from-firrtl \
    GRHSIM_FIRRTL_LAYERS='Verification.Assert Verification.DiffTest'
```

### XiangShan SystemVerilog

GRHSIM can also compile the split SystemVerilog files from XiangShan's
`sim-verilog` target directly, preserving all 47 immediate assertions in
the single-core `DefaultConfig` design. Use a fresh build directory when
switching inputs. To select SystemVerilog, run the following build command.

```sh
make -j8 emu GRHSIM=1 CHISEL_TARGET=systemverilog WITH_CHISELDB=0 WITH_CONSTANTIN=0
```

The same CoreMark, waveform and snapshot commands below work with both
inputs when the corresponding features are enabled. Use
`CHISEL_TARGET=chirrtl` for the mixed FIRRTL + SV input on V3.

## 4. Run CoreMark

```sh
image=ready-to-run/coremark-2-iteration.bin
ref=ready-to-run/riscv64-nemu-interpreter-so
./build/emu -i "$image" --diff "$ref" -b 0 -e 0
```

Look for `Difftest enabled.` and `HIT GOOD TRAP at pc = 0x80001ca0`.
The V2 example completed 663,692 instructions in 301,713 guest cycles.
`-b` and `-e` set the logging window. To stop early during debugging,
add `-C 20000` for a 20,000-cycle limit.

Chisel `printf` messages, including KMHv3 performance counters, go to stderr.
This matches firtool's SystemVerilog output using `$fwrite(32'h80000002, ...)`.
Native SystemVerilog `$write` and `$display` still use stdout. Regenerate
and rebuild existing FIRRTL models to pick up this change.

This example uses the default memory model and no PGO. The
[CoreMark comparison](benchmarks.md) used DRAMsim3, so guest
cycle counts can differ. To use DRAMsim3, export `DRAMSIM3_HOME` pointing
to a built DRAMsim3 checkout and add `WITH_DRAMSIM3=1` to the build.

## Record a cycle window

For the V3 example, rebuild with `EMU_TRACE=fst` instead of `EMU_TRACE=0`
to enable waveforms. Add `EMU_SNAPSHOT=1` if you also need snapshots.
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

## Measure a XiangShan module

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
grhsim-coverage --annotate build/annotated --html build/coverage-html --json build/coverage.json build/coverage.dat
```

Open `build/coverage-html/index.html` or [review the JSON](coverage.md#review-uncovered-lines-in-json)
in `build/coverage.json`. The HTML report shows the original
FIRRTL or SV locations. Text listings are generated for SV and Verilog.

For split SV, add `CHISEL_TARGET=systemverilog`, use
`bosc_InstrMMIOEntry` and replace `inner.instrUncache` with
`inner_instrUncache` in the path. DiffTest collects coverage across
the run only when `--dump-coverage` is supplied. The waveform window
controls only FST sampling. Give each concurrent run a different
`GRHSIM_COVERAGE_PATH` or let DiffTest choose a per-process file.

## Save and resume CoreMark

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
