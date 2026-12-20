# Measuring line, branch and FSM coverage

[GRHSIM](../README.md) · [Waveforms](waveform.md) · [XiangShan setup](../README.md#run-xiangshan-with-difftest)

Choose coverage points when generating the model, collect hits while
running each test and combine the reports afterward. For a large design,
start with one module. The generated observer reconstructs predicates
from the original inputs and retained state without adding counters to
the production model's `eval()`.

## Try the accumulator

After [installation](../README.md#install), run the mixed FIRRTL and
SystemVerilog example.

```sh
cd "$GRHSIM_HOME"
make example-debug
grhsim-coverage --missing --expect-arc value=0,3 --expect-arc value=3,6 \
    --expect-arc value=6,9 build/debug/coverage.tsv
```

```text
lines        5/5  100.00%
branches     0/0  n/a
states       3/4  75.00%
  miss value 9
target arcs  2/3  66.67%
  miss value 6 9
observed 2 distinct state changes
```

The [testbench](../example/debug.cpp) samples the accumulator six times.
The register holds 0, 0, 0, 3, 3 and 6. The [waveform](waveform.md#try-the-accumulator)
shows the adder producing 9 on the last sample, one rising edge before
the register would store it. All five executable lines ran. This design
has no reported branch arms, so branch coverage is `n/a`.

## Select points at generation time

| Generator option | Selection |
| --- | --- |
| `--coverage` | Line, branch and finite-state machine (FSM) coverage |
| `--coverage-line`, `--coverage-branch`, `--coverage-fsm` | Any combination of individual kinds |
| `--coverage-module 'Core*'` | Restrict automatic discovery to matching module definitions. Repeat for more modules |
| `--fsm u_core.phase=0,1,2,3` | Enable FSM coverage and declare the expected state values for this register |

Use module **names** for `--coverage-module` and an **instance path**
below the top for `--fsm`. Quote shell globs. An explicit state list
overrides the inferred domain for that register. Specify each path once
with distinct unsigned decimal values that fit the 1–64 bit register.
The accumulator uses a data register as a small, explicit example.

## Control collection from C++

Generate a coverage-only model. This example needs no FST library.

```sh
grhsim --top-module Accumulator --Mdir build/cov \
    --coverage --fsm value=0,3,6,9 example/Accumulator.fir example/Adder.sv
```

Save the following as `cov.cpp`. The extra cycle lets the register
reach 9. Construct the observer after initialization and keep the model
alive for the observer's lifetime.

```cpp
#include "grhsim_Accumulator.hpp"

int main() {
    GrhSIM_Accumulator dut;
    dut.init();
    GrhSIM_Accumulator::Debug debug(dut);
    for (unsigned t = 0; t < 8; ++t) {
        dut.clock = t % 2;
        dut.reset = t < 2;
        dut.data = 3;
        debug.eval();
    }
    debug.write_coverage("build/cov/run.tsv");
    return dut.total == 9 ? 0 : 1;
}
```

Use the [testbench Makefile](../README.md#link-a-c-testbench) from the
README. The summary should now show four visited states and one hit
out of the one requested transition.

```sh
make -f run.mk -j4 MODEL=build/cov TB=cov.cpp
grhsim-coverage --missing --expect-arc value=6,9 build/cov/run.tsv
```

- Collection starts enabled in the standalone observer. Call `debug.eval()`
  once per step. It calls `dut.eval()` internally.
- Pause with `debug.configure_coverage(false)`. Resume with
  `debug.configure_coverage(true)` before driving the next transition.
  Use `debug.reset_coverage()` to clear counters between test phases.
- Counters are separate from model snapshots. After restoring a snapshot,
  call `debug.resync()` before changing inputs to avoid counting a transition
  across the restore. If using [discarded register history](waveform.md#cost-and-missing-signals),
  restoring that history also resynchronizes the observer.

## Interpret the counts

| Metric | What counts as a hit |
| --- | --- |
| Line | Any executable site on that source line ran in any instance. Hits are summed across sites and instances |
| Branch | A particular arm ran at a given site and instance. Examples include SV `if`, `case` and conditional expressions, and FIRRTL `when` and `mux` |
| State | The register had the declared value after evaluation |
| Target arc | Two consecutive samples changed from the specified start state to the specified end state |

Clocked statements use pre-update predicates at detected edges. A
state-dependent edge detector also samples the settled boundary.
Combinational conditions and FIRRTL dataflow are sampled once per
completed evaluation. A half-cycle driver can therefore count two hits
per cycle. These samples do not capture intermediate glitches.

Automatic FSM candidates include SV enums and constant case labels,
and FIRRTL registers compared with multiple constants. Review the
inferred states against the RTL. The reader reports distinct observed
changes, excluding self-loops. It computes a transition percentage only
for the legal changes you list with repeated `--expect-arc PATH=FROM,TO`.
Both endpoints must be distinct declared states. The state list alone
does not specify which transitions are legal.

## Read and merge reports

Give each run a separate output path. Use reports from the same generated
model. The reader checks site labels and declared states before adding
counts. For example, combine two tests and export LCOV in one pass.

```sh
grhsim-coverage --merge combined.tsv --lcov combined.info run1.tsv run2.tsv
grhsim-coverage --missing combined.tsv
```

LCOV contains line and branch records. Keep the TSV for instance names,
state visits, transitions and reconstruction gaps. Its columns are
`site`, `kind`, `source`, `arm`, `instance`, `from`, `to` and `hits`.
Source locations refer to the ingested SV or FIRRTL file, line and column.

| Example TSV fields | Meaning |
| --- | --- |
| `kind=fsm`, `from=6`, `to=-` | Visits to declared state 6 |
| `kind=fsm`, `from=6`, `to=9` | Observed changes from 6 to 9 |
| `kind=fsm`, `from=12`, `to=?` | Visits to an unexpected state 12 |
| `kind=unavailable-branch` | A branch could not be reconstructed. The reason appears in `from` |

A zero-hit point was measurable but unvisited. An `unavailable-*` point
could not be measured safely, for example because it depends on a
discarded register or a DPI result that would require another call.
Check `debug-unavailable.tsv` in the model directory and use `--missing`
to see both categories. An `incomplete coverage` warning means the
percentages exclude unavailable points, even when the result reads 100%.

## Measure one XiangShan module

Follow the [CoreMark setup](../README.md#4-run-coremark) for the matching
DiffTest checkout. From `$NOOP_HOME`, select the instruction MMIO entry
module and declare a state domain for one instance. This example leaves
waveform support off.

```sh
entry=cpu.l_soc.core_with_l2.core.frontend.inner.instrUncache.entries_0
make -j8 emu GRHSIM=1 WITH_CHISELDB=0 WITH_CONSTANTIN=0 EMU_TRACE=0 EMU_COVERAGE=1 \
    GRHSIM_COVERAGE_FLAGS="--coverage --coverage-module InstrMMIOEntry --fsm $entry.state=0,1,2,3"
GRHSIM_COVERAGE_PATH="$PWD/build/entry.tsv" ./build/emu \
    -i "$image" --diff "$ref" -b 0 -e 0 --dump-coverage
grhsim-coverage --missing build/entry.tsv
```

`EMU_COVERAGE=1` builds support. DiffTest collects across the run only
when given `--dump-coverage`. The waveform window does not limit coverage.
Omit `GRHSIM_COVERAGE_PATH` for a per-process filename. For split SV,
add `CHISEL_TARGET=systemverilog`, use `bosc_InstrMMIOEntry` and replace
`inner.instrUncache` with `inner_instrUncache`. To collect both kinds of
output, see the [combined example](../README.md#measure-a-xiangshan-module).
