# Four-state simulation (experimental)

## Map four-state RTL

Use `--logic-domain 4state` with `--top-module` to generate a C++ model with
paired ports. Both modes share SV ingestion and hierarchy flattening. The
`grhsim-simplify-two-state-map` pass selects the mapping before event import.
The default `2state` mode keeps the existing port layout.

For each four-state port `data`, the model exposes `data` (aval) and
`data__bval` (bval). The bit pairs (0,0), (1,0), (1,1), (0,1) encode
0, 1, X, Z respectively. To drive `4'b10xz`, set `data = 10` and
`data__bval = 3` before calling `eval()`. Set both fields on each drive,
including clearing bval for known data. The first evaluation seeds ordinary
edge history. See [the model tests](../tests/map) and run `make test-map` after
rebuilding the source installation.

The four-state mapper tracks whether values can contain X or Z through
combinational logic and state feedback. It omits internal masks for proven
binary values. A four-state output that is always known still exposes its
`__bval` field and drives it to zero. Four-state inputs always accept X/Z.

This mode targets single-driver RTL. The [`--uvm` launcher](uvm.md) still uses two-state
ports. A custom SVVM library can export `svvm_model_v2` as described in
[`model.hpp`](../wolvrix/include/svvm/model.hpp). The aval and bval buffers
each use `ceil(width / 64)` words per port in adapter order, least significant
word first. Each new port starts on a word boundary. For instance, a 130-bit
port uses words 0 through 2 and the following clock uses word 3. SVVM ignores
padding in the last word. The two-state V1 interface uses the same word
layout with a single value buffer. Each fixed-size unpacked array element
starts on its own word boundary and can span multiple words.

In a single four-state model, supported DPI imports with scalar `logic`
and packed `logic` arguments preserve X and Z. A packed DPI vector uses
32-bit aval/bval pairs in `svLogicVecVal` order. The DUT supports input and
output arguments and scalar returns. The SVVM testbench also supports inout
arguments. Two-state arguments still map unknown bits to zero. Multi-driver
resolution, four-state DUT inout ports, waveform decoding and coverage
remain outside this implementation.

For single-threaded four-state evaluation without debug features,
`--guarded-four-state` builds a specialized model and a full fallback.
An unknown input, an unproven unknown write or exhaustion of the 128 MiB
history payload budget can trigger replay and permanent fallback until
`init()`. The generated model exposes `using_fallback()`. Account for the code of
both models, input history, DPI results and replay cost in benchmarks.
Use `--firrtl-init zero --firrtl-invalid zero` only when known zero values
are the intended FIRRTL initialization and invalid-value policies.

## Initialize four-state storage with SVVM

Choose one row for both sides of the [V2 model interface](../wolvrix/include/svvm/model.hpp).
The GRHSIM option applies at model generation with `--logic-domain 4state`.
Pass the SVVM option to the interpreter before `--`.

| Policy | GRHSIM DUT | SVVM testbench | When storage changes |
| --- | --- | --- | --- |
| Default | No randomization flag | No initialization seed | Implicit four-state SV storage starts as X. Explicit initializers apply normally. |
| Early | `--randomize-uninitialized` | `--init-seed N` | Fill implicit SV storage before initial processes run. Explicit initializers and later writes can still set X or Z. |
| Deferred | `--randomize-initial-x` | `--initial-x-seed N` | After time zero settles, replace each remaining storage X with a random 0 or 1 once. Preserve 0, 1 and Z. |

The two randomization options are mutually exclusive on each side.
The deferred policy requires a single model and excludes `--guarded-four-state`.
FIRRTL has a separate `--firrtl-init unknown|zero|random` policy (default
`unknown`). With `--randomize-initial-x`, the mapper defers the generated
four-state FIRRTL random fill until the same time-zero step. Explicit
`$random` calls still execute at initialization. `--firrtl-invalid` controls
invalid values independently.

For a single four-state model with `--randomize-initial-x` and no internal
observers, GRHSIM packs eligible 1–32 bit values into one machine word
and uses a partition capacity of 8. The low half holds aval and the high
half holds aval XOR bval. Port values and the random stream per declaration
stay the same. Pass `--no-packed-logic` when generating the
model to compare with separate planes and capacity 64. Waveform, snapshot,
backdoor and debug reconstruction builds keep the separate representation.
Use `--packed-logic` to test packing without randomization at capacity 64.
Pass `--simplify-stats PATH` to write the model statistics before partitioning.

Use an unsigned decimal 64-bit seed, including zero. A generated model with
the seeded overload treats `init()` as `init(1)`. The adapter must call
`init(N)` when creating the DUT to select another seed. The SVVM option sets
the testbench seed only. Each side derives a stream per declaration from
its name and seed. The initialization draws leave SVVM's `--seed` stream
for `$random` and `$urandom` unchanged.

The experimental DiffTest `grhsim4state` adapter accepts
`+grhsim-init-seed=N` (default 1) and supplies that seed to both sides.
It selects `--initial-x-seed` when the DUT implements `randomize_initial_x()`
and `--init-seed` for an early, seeded DUT. This plusarg belongs to that
adapter. Other V2 integrations must set the two seeds themselves.

### Connecting the time-zero callback

For the deferred policy, export this optional symbol alongside
`svvm_model_v2` in the [adapter](../tests/map/four-state/power_adapter.cpp). Here
`Dut` is the generated class and `ptr` is the instance returned by `create`.

```cpp
extern "C" void svvm_model_randomize_initial_x(void* ptr) {
    static_cast<Dut*>(ptr)->randomize_initial_x();
}
```

1. SVVM drains time-zero active processes, `#0` delays, nonblocking
   assignments and observed updates. X values remain visible during these steps.
2. SVVM fills residual X bits in static four-state integral variables and
   fixed-size arrays in modules and interfaces. It skips nets and whole
   variables driven by a continuous assignment or a DUT output, following
   full-width port aliases. A partial packed connection or an unpacked
   element leaves the entire declaration eligible, including the connected
   bits. An X stored from an expression
   qualifies just like an explicit X literal. A continuous `assign q = 'x`
   keeps driving X.
3. SVVM calls the hook once per participating instance, then reevaluates
   the model even if its inputs stayed constant. Only changes to a driver
   are propagated again, preserving filled bits on partial connections.
   Without the hook, the
   interpreter leaves DUT storage to the adapter. A direct C++ driver must
   call `randomize_initial_x()` after settling time zero and then `eval()`.
   Repeated fills have no effect until the next `init()`.
4. Changes can wake sensitive processes at time zero. Their new X writes
   and subsequent runtime X/Z writes survive.

The [four-state tests](../tests/map/four-state/README.md) exercise time-zero
initialization, port updates and X/Z propagation.
SVVM publishes the initial V2 snapshot before the first `#0` read. With
the RTL available, it can also publish input-only continuous outputs before
the inactive region. The proof follows ordinary child ports and complete,
disjoint assignments without strengths or delays. State-dependent outputs
continue through the nonblocking assignment queue. A separate first-edge
test covers direct one-bit clocks driven high at time zero, including a
static initializer. The first evaluation of a bare C++ model still seeds
edge history. The testbench supports floating wires. The four-state DUT
mapper requires an explicit driver for Z.
