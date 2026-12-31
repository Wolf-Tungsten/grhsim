# Measuring RTL coverage

[GRHSIM](../README.md) · [Waveforms](waveform.md) · [XiangShan setup](xiangshan.md)

Choose coverage points when generating the model, collect hits while
running each test and combine the reports afterward. For a large design,
start with one module. The generated observer reconstructs predicates
from the original inputs and retained state without adding counters to
the production model's `eval()`.

## Try the accumulator

After [installation](../README.md#1-install), run the mixed FIRRTL and
SystemVerilog example.

```sh
cd "$GRHSIM_HOME"
make example-debug
grhsim-coverage --missing --expect-arc value=0,3 --expect-arc value=3,6 \
    --expect-arc value=6,9 build/debug/coverage.dat
```

```text
lines        4/4  100.00%
branches     0/0  n/a
toggles      21/100  21.00%
  ... 79 missed toggle directions omitted ...
states       3/4  75.00%
  miss value 9
target arcs  2/3  66.67%
  miss value 6 9
observed 2 distinct state changes
```

The [testbench](../example/debug.cpp) samples the accumulator six times.
The register holds 0, 0, 0, 3, 3 and 6. The [waveform](waveform.md#try-the-accumulator)
shows the adder producing 9 on the last sample, one rising edge before
the register would store it. All four FIRRTL connections ran. The SV adder uses a continuous assignment. This design
has no reported branch arms, so branch coverage is `n/a`.

## Select points at generation time

| Generator option | Selection |
| --- | --- |
| `--coverage` | Line, branch, condition, toggle and finite-state machine (FSM) coverage |
| `--coverage-line`, `--coverage-branch`, `--coverage-fsm`, `--coverage-condition`, `--coverage-toggle` | Any combination of individual kinds |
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
    debug.write_coverage("build/cov/run.dat");
    return dut.total == 9 ? 0 : 1;
}
```

Use the [testbench Makefile](model.md#link-a-c-testbench) from the
model guide. The summary should now show four visited states and one hit
out of the one requested transition.

```sh
make -f run.mk -j4 MODEL=build/cov TB=cov.cpp
grhsim-coverage --missing --expect-arc value=6,9 build/cov/run.dat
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
| Line | One executable statement at a source file, line and column. Hits are summed across instances and unrolled copies of that statement |
| Branch | A particular arm ran at a given site and instance. Examples include SV `if`, `case` and conditional expressions, and FIRRTL `when` and `mux` |
| Condition | An active expression matched a tracked input combination or selector outcome |
| Toggle | One bit of a named signal made a transition in the specified direction between consecutive settled evaluations |
| State | The register had the declared value after evaluation |
| Target arc | Two consecutive samples changed from the specified start state to the specified end state |

For example, the source line `if (a) q = b;` contributes two points.
If the decision runs four times with `a` always zero, the report shows
`1/2` for this line. An explicit null statement such as `default: ;` has
a point. An empty block, an uninitialized declaration and a loop variable
declared in a `for` header have no separate points. The loop header itself
has one point. FIRRTL retains its existing statement selection.

SV continuous assignments and initialized nets are recorded separately.
Use `grhsim-coverage --include-continuous` to add them to the denominator.
An assignment-only module can therefore show `0/0` by default. Rebuild
older models to distinguish continuous assignments from procedural ones.

For an initial block folded during import, the observer records the
startup path through sequential statements and simple `if` branches at
the first evaluation. More complex folded constructs such as loops and
case statements are opaque here. Their bodies have no separate probes.
This is the initialization selected at import, not a time-zero event trace.

Clocked statements use pre-update predicates at detected edges. A
state-dependent edge detector also samples the settled boundary.
Combinational conditions and FIRRTL dataflow are sampled once per
completed evaluation. A half-cycle driver can therefore count two hits
per cycle. These samples do not capture intermediate glitches.

Condition patterns list the input values in source order. AND tracks all
ones and each single zero. OR tracks all zeros and each single one.
For example, `if (a && b)` has two branch arms and three condition
patterns. Samples `00`, `10`, `11` hit both branches but only `10` and
`11` of the three patterns. Only `01` covers the remaining point.
The observer uses already lowered signals and never re-executes source
functions. The parent path and event still gate the entire expression.

Consecutive identical operators form one group. XOR and XNOR enumerate
all binary patterns up to ten inputs per group. Longer chains retain
nested groups to bound the table size. A fixed input is shown as `-`,
as in `0-` and `1-` for `a && 1'b1`. A controlling constant eliminates
the group. Mixed operators also have their own subexpression points.
For example, `(a || b) && c` tracks the OR inputs and separately pairs
the OR result with `c`. This metric does not test MC/DC independence.

SV instrumentation covers logical operators, single-bit bitwise operators,
comparisons and ternary selectors in supported assignments and decisions.
A ternary expression samples only the selected arm. Comparisons and
selectors use `true` and `false`. A plain `if (a)` or a case item contributes
branch arms only. FIRRTL applies the same patterns to one-bit AND, OR and
XOR predicates of `when` and `mux`, and tracks mux selector outcomes.
Regenerate the model and coverage baseline when changing instrumentation.
The reader accepts older true/false term reports, but their denominators
are different.

Each packed signal contributes two toggle points per bit, including
unchanged bits. The arm `state[128]:0->1` denotes a rise at offset 128
from the least significant bit. The first evaluation after startup, reset
of the coverage counters or resynchronization establishes a baseline.
For example, samples `1, 1, 0, 1` produce one fall and one rise.
The observer tracks named packed ports and internal signals in the
two-state model. Unpacked memories are excluded. Use `--coverage-module`
to limit report size for wide designs. Generated ordinary SVVM wrapper
ports are excluded.

Automatic FSM candidates include SV enums and constant case labels,
and FIRRTL registers compared with multiple constants. Review the
inferred states against the RTL. The reader reports distinct observed
changes, excluding self-loops. It computes a transition percentage only
for the legal changes you list with repeated `--expect-arc PATH=FROM,TO`.
Both endpoints must be distinct declared states. The state list alone
does not specify which transitions are legal.

## Annotate SV and generate HTML

The simulator only writes counters. A GRHSIM `.dat` uses the same
tab-separated records as earlier GRHSIM `.tsv` files. Both extensions
work with `grhsim-coverage`. Verilator uses a different data format.
Keep the input RTL at the recorded paths and on the revision that
generated the model. The tool reads the source when building the report.

```sh
grhsim-coverage --annotate build/debug/annotated --annotate-all \
    --html build/debug/html --expect-arc value=0,3 --expect-arc value=3,6 \
    --expect-arc value=6,9 build/debug/coverage.dat
```

Open `build/debug/html/index.html` locally. Keep the HTML directory
together when sharing it. No server or external assets are required.
The report contains RTL text and file paths. Share it only with readers
who have access to that design.

| Option | Output |
| --- | --- |
| `--include-continuous` | Include continuous assignments and net initializers in line coverage. The merged raw data always retains them. |
| `--annotate DIR` | Line-aligned `*_annotated.sv` or `*_annotated.v` listings for files with missed or unavailable points. Also supports SV and Verilog headers |
| `--annotate-all` | Include fully covered files in the listings. Use with `--annotate` |
| `--annotate-min N` | Require at least N hits for a line, branch arm, condition outcome or toggle direction. Defaults to 1. Raw counts and FSM targets stay unchanged |
| `--html DIR` | Index, source pages for all measured files, state visits, observed and requested transitions, and unavailable points |

Use a separate output directory per report. Text listings are for
inspection only. They preserve source line numbers. A blank margin
means no line counter, a number gives the hit count, and a `%` prefix
marks a count below the threshold. For multiple points on one line, the
margin shows the minimum count and the listing gives each column's hits.
HTML shows covered/total for that line. Branch details follow the source
on the same line. The HTML index links to missed lines and arms.
Files larger than 8 MiB show only measured locations in HTML, with
their original line numbers.

Branch shares divide each arm's count by the total for that condition
at the same file, line, column and instance. If no arm ran, the share
is `n/a`. Merging runs adds counts before computing the share. Use
`--expect-arc` to include legal but unobserved transitions.

## Review uncovered lines in JSON

Export a report from one run or several runs of the same generated
model. JSON export alone works even if the RTL files are on another
machine. `make example-debug` also writes `build/debug/coverage.json`.

```sh
grhsim-coverage --json coverage.json run1.dat run2.dat
jq -r '.files[] | select(.uncovered_lines | length > 0) |
  [.path, (.uncovered_lines | join(","))] | @tsv' coverage.json
```

The optional `jq` command prints one row per file with misses. For example,
`Core.sv` followed by `3,12` means that lines 3 and 12 were below the hit
threshold. Open those lines in the RTL revision used to generate the
model. To find missed branch arms even on covered lines, run

```sh
jq '.files[] | .path as $path | .branches[] | select(.covered == false) |
  {path: $path, line, column, instance, arm, hits}' coverage.json
```

The UTF-8 report uses `schema_version: 1`. Counts are summed across
`inputs` before applying `minimum_hits` (`--annotate-min`, default 1).

| Field | Interpretation |
| --- | --- |
| `summary` | `covered` and `total` for lines, branches, conditions, toggles, states and target arcs. A zero total means no points in that category. |
| `files[].conditions[]`, `files[].toggles[]` | Site, line, column, instance, arm, hits and `covered`. The arm identifies the input pattern, Boolean result or bit and transition direction. |
| `files[].path` | Original source path, including FIRRTL files. No source text is embedded. |
| `files[].line_points[]` | One row per line and column with aggregated `hits` and `covered`. These points determine `summary.lines`. |
| `files[].line_hits` | One-based line numbers as string keys, with hit counts summed over all sites and instances. Absent lines have no measurable line counter. |
| `files[].uncovered_lines` | Sorted integer line numbers with at least one point below `minimum_hits`. Branch misses are tracked separately. |
| `files[].branches[]` | Site, line, column, instance, arm, hits and `covered`. The observed `probability` ranges from 0 to 1 and is `null` when no arm ran at that location and instance. |
| `states`, `unexpected_states` | Visits by instance and state value. Only declared states enter the denominator. |
| `observed_arcs`, `target_arcs` | Changes by instance, `from`, `to` and hits. Repeat `--expect-arc` at export to include required transitions with zero hits. States and arcs always require one hit. |
| `unavailable` | Kind, original source location, arm, instance and reason for each reconstruction gap. These points are excluded from totals and misses. |

## Read and merge reports

Give each run a separate output path. Use reports from the same generated
model. The reader checks site labels and declared states before adding
counts. For example, combine two tests and export LCOV in one pass.

```sh
grhsim-coverage --merge combined.dat --lcov combined.info --html combined-html run1.dat run2.dat
grhsim-coverage --missing combined.dat
```

LCOV writes one `DA` count per physical line using its least-hit point,
so a missed statement stays visible. Keep the TSV for instance names,
condition outcomes, toggle directions, state visits, transitions and reconstruction gaps. Its columns are
`site`, `kind`, `source`, `arm`, `instance`, `from`, `to` and `hits`.
Source locations refer to the ingested SV or FIRRTL file, line and column.

| Example TSV fields | Meaning |
| --- | --- |
| `kind=continuous` | SV net initializer or continuous assignment |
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

Follow the [CoreMark setup](xiangshan.md#4-run-coremark) for the matching
DiffTest checkout. From `$NOOP_HOME`, select the instruction MMIO entry
module and declare a state domain for one instance. This example leaves
waveform support off.

```sh
entry=cpu.l_soc.core_with_l2.core.frontend.inner.instrUncache.entries_0
make -j8 emu GRHSIM=1 WITH_CHISELDB=0 WITH_CONSTANTIN=0 EMU_TRACE=0 EMU_COVERAGE=1 \
    GRHSIM_COVERAGE_FLAGS="--coverage --coverage-module InstrMMIOEntry --fsm $entry.state=0,1,2,3"
GRHSIM_COVERAGE_PATH="$PWD/build/entry.dat" ./build/emu \
    -i "$image" --diff "$ref" -b 0 -e 0 --dump-coverage
grhsim-coverage --annotate build/annotated --html build/entry-html --json build/entry.json build/entry.dat
```

`EMU_COVERAGE=1` builds support. DiffTest collects across the run only
when given `--dump-coverage`. The waveform window does not limit coverage.
In the pinned DiffTest revision, omitting
`GRHSIM_COVERAGE_PATH` writes `$NOOP_HOME/build/<timestamp>-<pid>.grhsim.coverage.dat`.
From the corresponding XiangShan checkout, `make coverage GRHSIM=1`
combines these files and writes `build/grhsim-coverage/index.html` and
`build/grhsim-coverage/annotated/`. Keep only runs of the same model in
that selection. For a particular run, specify the file explicitly.

```sh
make coverage GRHSIM=1 COVERAGE_DATA="$PWD/build/entry.dat" \
    COVERAGE_DIR="$PWD/build/entry-report" GRHSIM_REPORT_FLAGS=--annotate-all
```

For split SV,
add `CHISEL_TARGET=systemverilog`, use `bosc_InstrMMIOEntry` and replace
`inner.instrUncache` with `inner_instrUncache`. To collect both kinds of
output, see the [combined example](xiangshan.md#measure-a-xiangshan-module).
