# Recording FST waveforms

[GRHSIM](../README.md) · [Coverage](coverage.md) · [XiangShan setup](xiangshan.md)

Choose the signals when generating the model and the time window when
running it. For a first look inside a large design, start with
`--trace-level default`, one instance filter and a few cycles.

## Try the accumulator

### Standalone Makefile

After [installing GRHSIM](../README.md#1-install), put `grhsim` on `PATH`.
Save the following as `Makefile` in an empty writable directory. Keep the
tabs before each recipe command. Both installations supply the example
RTL and testbench. The wheel needs no source checkout. Both installations
use system zlib. On Ubuntu, install `zlib1g-dev` if needed. The GRHSIM test
image already includes it.

```makefile
FST_CPPFLAGS := $(shell grhsim --cflags)
FST_LDLIBS := $(shell grhsim --ldflags)
EX := $(shell dirname "$$(grhsim --skill-path)")/../../example

.PHONY: wave
wave:
	grhsim --top-module Accumulator --Mdir obj --trace-match 'adder.*' --coverage \
		"$(EX)/Accumulator.fir" "$(EX)/Adder.sv"
	$(MAKE) -C obj CPPFLAGS="$(FST_CPPFLAGS)"
	clang++ -std=c++20 -Iobj $(FST_CPPFLAGS) "$(EX)/debug.cpp" \
		obj/libgrhsim_Accumulator.a $(FST_LDLIBS) -o obj/sim
	./obj/sim
```

Run `make wave`. The testbench writes `accumulator.fst` and `coverage.dat`
in the current directory.

For your own design, replace the example inputs, top name, model archive
and testbench. Use `--trace-fst` for ports and state or choose a matching
signal pattern. Keep `--coverage` if your testbench calls `write_coverage()`.

Use `grhsim --cflags` for the include path to `fstapi.h`. Keep the C++20
compiler options for your testbench. Place `grhsim --ldflags` **after**
the model archive so the linker sees libfst before its zlib dependency.
Both installations return the absolute path to their libfst archive followed by `-lz`.

For build systems that need individual paths, `grhsim --fst-include`
prints the header directory and `grhsim --fst-library` prints the libfst
archive path. Run each query separately.

With `clang++`, the generated Makefile enables precompiled headers by default
for models with at least 32 function translation units. Pass `GRHSIM_MODEL_PCH=0`
to disable them or `GRHSIM_MODEL_PCH=1` to enable them for smaller models.
Split debug sources share a separate precompiled header
with their own compiler flags. Run `make -C obj clean` before changing
compiler versions or flags.

### From a source checkout

```sh
cd "$GRHSIM_HOME"
make example-debug
```

The checkout example writes `build/debug/accumulator.fst`.

### Inspect the waveform

Open the generated FST file in a viewer such as GTKWave.
Add `clock`, `reset`, `data` and `total` under `Accumulator`, then add
`Accumulator.nets.adder.sum`. The [testbench](../example/debug.cpp)
drives 3 on `data` and samples every half cycle. Compare the registered
total with the combinational sum after each rising edge.

| Time (ns) | Reset | Total | Adder sum |
| ---: | ---: | ---: | ---: |
| 1 | 1 | 0 | 3 |
| 3 | 0 | 3 | 6 |
| 5 | 0 | 6 | 9 |

The sum reaches 9, but the run ends before the next rising edge can
store it. This explains the [missing state in the coverage report](coverage.md#try-the-accumulator).

### Read the instance tree

The top scope holds the public ports. Both `state` (retained storage)
and `nets` (reconstructed signals) preserve the instance tree, including
module types and generate scopes. For example, `Top.state.pipeline.stage.saved`
is the register `saved` in the instance `stage` inside `pipeline`.
Only branches containing selected signals appear. Use `--trace-level all`
to include private and oversized nets; this cannot restore optimized-away storage.

FST records port directions. Bundle fields are dotted **signal names**,
not additional modules. For example, `Top.nets.pipeline.stage.bus.payload.data`
has one input named `bus.payload.data` in the `stage` scope. The generated
C++ port names still use `__DOT__`; the text state dump is unchanged.

## Select signals at generation time

| Signal selection | Standalone generator | DiffTest with `EMU_TRACE=fst` |
| --- | --- | --- |
| Top ports and persistent model state | `--trace-fst` or `--trace-level state-only` | `GRHSIM_TRACE_LEVEL=state-only` |
| Ports, state and recoverable named nets, with the size limits below and no underscore-prefixed nets or scopes | `--trace-level default` | `GRHSIM_TRACE_LEVEL=default` (implicit) |
| All ports, state and recoverable nets, including private names and large arrays | `--trace-level all` or `--trace-all` | `GRHSIM_TRACE_LEVEL=all` or `EMU_TRACE_ALL=1` |

The unfiltered default follows Verilator's default limits of 4096 bits
per declaration (including all array elements) and 32 unpacked elements
per array for SV inputs. For designs
with FIRRTL inputs, the array limit applies to FIRRTL memories, not to
vectors that firtool can expand into individual SV signals. These limits
apply to waveform declarations, not to simulation or text state dumps.
An explicit `--trace-match` bypasses the size limits. Use `all` to inspect
large memories without a filter.

Multiple names can refer to the same FST handle. A reader should use
each declaration's handle rather than its position in the hierarchy.

The standalone generator omits FST support unless requested. Any trace
level or `--trace-match` enables it. In DiffTest an explicit level takes
precedence over `EMU_TRACE_ALL`. Use `EMU_TRACE=0` to omit FST support.

For example, generate a model with internal signals from the adder.

```sh
grhsim --top-module Accumulator --Mdir build/wave \
    --trace-level default --trace-match 'adder.*' \
    example/Accumulator.fir example/Adder.sv
```

- Start each path below the top. Omit the FST-only `nets` scope. Quote
  globs so the shell passes them unchanged. A wildcard can span dots.
  Use dots for bundle fields too, as in `pipeline.stage.bus.payload.data`.
  The older `pipeline.stage.bus__DOT__payload__DOT__data` spelling also works.
- Repeat `--trace-match` to include more paths. Filters narrow the
  reconstructed signals only. Top ports and persistent state remain.
- Use `--trace-level all --trace-match 'adder.*'` to keep private names
  within the selection. Bare `--trace-match` also permits private names.
  The shorthand `--trace-all` and the level `state-only` each conflict
  with `--trace-match`.

## Sample from C++

For `state-only`, use the [model API example](#state-only-waveforms).
For `default` and `all`, use the generated `Debug` observer for both
opening and dumping the FST. Keep the model alive while the observer
exists. Only one owner should control a model's waveform.

Save this as `wave.cpp` in the checkout. It simulates six half cycles and
records only the last four. The timestamps passed to `dump_waveform`
are in nanoseconds. Drive inputs, evaluate once, then dump the settled
values at increasing times.

```cpp
#include "grhsim_Accumulator.hpp"

int main() {
    GrhSIM_Accumulator dut;
    dut.init();
    GrhSIM_Accumulator::Debug debug(dut);
    debug.configure_waveform(true, "build/wave/window.fst");
    for (unsigned t = 0; t < 6; ++t) {
        dut.clock = t % 2;
        dut.reset = t < 2;
        dut.data = 3;
        dut.eval();
        if (t >= 2) debug.dump_waveform(t);
    }
    debug.configure_waveform(false);
    return dut.total == 6 ? 0 : 1;
}
```

Use the [testbench Makefile](model.md#link-a-c-testbench) from the
model guide with the model generated above.

```sh
make -f run.mk -j4 MODEL=build/wave TB=wave.cpp \
    CPPFLAGS="$(grhsim --cflags)" \
    LDLIBS="$(grhsim --ldflags)"
```

For [coverage](coverage.md#control-collection-from-c) or history tracking,
replace `dut.eval()` with `debug.eval()`. It advances the model once.
Calling both would evaluate the same step twice.

## State-only waveforms

Generate with `--trace-fst` to make tracing available. The testbench
chooses when to open the file and which evaluations to record. Save this
short testbench as `trace.cpp` alongside [`run.mk`](model.md#link-a-c-testbench).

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
    CPPFLAGS="$(grhsim --cflags)" \
    LDLIBS="$(grhsim --ldflags)"
```

Open `build/accumulator.fst` in an FST viewer. Each call to
`dump_waveform(t)` samples the evaluated model at time `t` in nanoseconds.
The first rising edge resets the total and the second sets it to 3.

## Capture a XiangShan window

Follow the [XiangShan walkthrough](xiangshan.md)
through the [CoreMark setup](xiangshan.md#4-run-coremark). From
`$NOOP_HOME`, build a mixed-input emulator with a filter on one instruction
MMIO entry, then record cycles 10000 through 10003 inclusive.

```sh
entry=cpu.l_soc.core_with_l2.core.frontend.inner.instrUncache.entries_0
make -j8 emu GRHSIM=1 WITH_CHISELDB=0 WITH_CONSTANTIN=0 EMU_TRACE=fst \
    GRHSIM_TRACE_LEVEL=default GRHSIM_TRACE_FLAGS="--trace-match $entry.*"
./build/emu -i "$image" --diff "$ref" -b 10000 -e 10003 \
    --dump-wave --wave-path="$PWD/build/entry.fst"
```

`--dump-wave` samples one edge per cycle outside reset. The edge depends
on the DiffTest adapter revision. Use `--dump-wave-full` for both edges.
A new window only needs another emulator invocation. Regenerate
the model when changing the level or signal selection. For split SV, add
`CHISEL_TARGET=systemverilog` and change `inner.instrUncache` to
`inner_instrUncache`. For a late failure, [resume a snapshot](xiangshan.md#save-and-resume-coremark)
near the failing cycle.

## Cost and missing signals

Deep tracing uses a second frontend pass to generate a separate observer.
This increases generation time, memory use and compilation work.
Trace levels select what the observer tries to recover, not which
optimizations the simulator may use. Even `all` can omit a register that
has no remaining readers or a latch removed by clock-gate folding.
Before sampling internal signals the observer completes any pending
falling edge. Opening an FST does not change the model's clock fast path.
For ordinary waveform-only runs, reconstruction happens at dump time. The first
sample evaluates every selected block. Later samples can reuse its results
when the inputs and retained state it reads are unchanged. Reopening the
waveform starts a fresh sample sequence.

If a signal is missing, check the level, the instance path and
`debug-unavailable.tsv` in the model directory. If all matched internal
nets are unavailable, the FST still contains ports and retained state.
A named filter that matches no net remains an error. The observer cannot
safely replay external side effects such as DPI calls. For a discarded
deterministic register, try `--debug-history` and call `debug.eval()`
from initialization, even outside the capture window. This adds work
on every step. A late snapshot of the optimized model alone cannot
supply the missing history.

When `manifest.json` sets `debug_history` to true, save observer history
with `debug.transfer_history(write, false)` after saving the model.
Immediately after loading the matching model snapshot, call
`debug.transfer_history(read, true)` with the same callback interface.
Use the same generated model for both operations. DiffTest transfers
history automatically.
