# Profile-Guided Partitioning: Basic `.grhsrc` State Trace & Warm-Start Guide

By default, GRHSIM uses **single-pass, zero-dependency static partitioning** (`native-km1` + predefined cost priors). No external files or environment variables are ever required.

When pushing large multi-CCD designs (such as XiangShan at 32T–96T) toward peak throughput, GRHSIM provides two **explicit, opt-in** profile-guided features with zero environment variables and zero external solver dependencies:

1. **Basic `.grhsrc` State Trace (`GrhSrc02` / `GrhSrc01`)**: Topology-independent RTL state & primary-input activity traces that feed the 64-lane bit-parallel `bool-diff` activity propagator (`grhsim-guide -source=bool-diff`). Capture **once** on a `1T` or `8T` build and reuse across `16T / 32T / 64T / 96T` topologies.
2. **Basic Warm-Start (`#GrhIslandAssign01` + `#GrhWarmStartProfile01`)**: Anchor a hierarchical State-Cut island layout and perform bounded boundary-cone refinement using real measured island/task ticks.

---

## 1. Basic `.grhsrc` Generation & Usage

### 1.1 Built-in `StateTraceWriter` Generation (No Testbench Changes Needed)

Compile any lightweight single-thread (or low-thread) model with `--emit-state-trace`:

```bash
grhsim --cc --threads 1 --top-module SimTop --Mdir obj_trace \
  --emit-state-trace SimTop.fir ...
```

When `--emit-state-trace` is omitted (the default), zero trace code or overhead is emitted.

Run the compiled simulator on a representative workload and trigger capture either via **runtime plusargs** (no testbench code edits if your harness forwards `+...` arguments) or programmatically via `RuntimeOptions::stateTrace`:

```bash
# Option A: via plusargs (e.g., XiangShan emu or SV/C++ harness forwarding plusargs)
./emu -i coremark.bin \
  +grhsim-state-trace=coremark.grhsrc \
  +grhsim-state-trace-start=20000 \
  +grhsim-state-trace-blocks=16 \
  +grhsim-state-trace-length=64 \
  +grhsim-state-trace-stride=2000 \
  +grhsim-state-trace-marginals=4096
```

Or in C++ testbench code:

```cpp
GrhSIM_SimTop::RuntimeOptions opts;
opts.stateTrace.path = "coremark.grhsrc";
opts.stateTrace.startEval = 20000;       // skip reset / boot
opts.stateTrace.blocks = 16;             // 16 x 64 = 1024 phases for correlated bool-diff
opts.stateTrace.blockLength = 64;        // phases per block (1..64)
opts.stateTrace.blockStride = 2000;      // stratified sampling stride
opts.stateTrace.marginalPhases = 4096;   // total toggle/nonzero sampling budget
opts.stateTrace.maxArraySnapshotBytes = 4096; // skip huge SRAMs from dense snapshots
GrhSIM_SimTop dut(opts);
```

The recorder divides the marginal budget evenly across block starts. Here it samples 256 evaluations from each of 16 starts, including each 64-evaluation block. Set the budget to at least `blocks * blockLength` to cover every block phase. Each window starts with a fresh pre-evaluation snapshot, so changes during gaps do not count as single-cycle toggles. Overlapping evaluations count once. The header records the actual number sampled, including when the run ends early.

Set `marginalPhases = 0` to record only blocks. With `blocks = 0`, the recorder collects only marginals starting at `startEval`. BoolDiff needs at least one block. The file is flushed when sampling completes or on model destruction.

### 1.2 `GrhSrc02` Binary Format Specification (Backward-Compatible with `GrhSrc01`)

All integers are little-endian unsigned integers:

1. **Magic (`8` bytes)**: `"GrhSrc02"` (the reader also accepts legacy `"GrhSrc01"`).
2. **Header (`6 x uint32_t`)**: `[nStates, nInputs, nBlocks, flags, margPhases, reserved]`.
3. **Input Symbol Table (`nInputs` records)**:
   - `[nameLen: u32, width: u32, name: char[nameLen]]`
   - Matched by port/value symbol name against the target graph's primary inputs (no fixed port-count limit).
4. **State Symbol Table (`nStates` records)**:
   - `[nameLen: u32, leafWidth: u32, leafCount: u32, leafBytes: u32, isArray: u32, name: char[nameLen]]`
   - Matched by RTL `operationSymbol` (and automatically maps onto bitplane-transposed `grhsim.bitplane.names` when bitplane transposition is enabled).
5. **Marginal Counters**:
   - `margToggle[nStates]: u32` — number of phases in `margPhases` where the state changed.
   - `margNz[nStates]: u32` — number of phases in `margPhases` where the state was non-zero.
6. **Stratified Delta Blocks (`nBlocks` records)**:
   - Block header: `[startEval: u64, length: u64 (1..64), isVal: u64]`
   - Initial non-zero pre-state snapshot: `nzCnt: u32`, followed by `nzCnt` tuples `[stateIdx: u32, leafIdx: u32, nBytes: u32, bytes[nBytes]]`.
   - `length` phase records, each containing:
     - `evalIdx: u64`
     - `piCnt: u32`, followed by `piCnt` pairs `[inputIdx: u32, low64Val: u64]`
     - `dCnt: u32`, followed by `dCnt` state deltas `[stateIdx: u32, leafIdx: u32, nBytes: u32, bytes[nBytes]]`.

> **Robustness across RTL edits**: Unknown symbols in the trace are safely ignored; newly added RTL states fall back smoothly to the static prior / `--state-trace-cold-floor`.

### 1.3 Consuming `.grhsrc` During Code Generation

Pass one or more `--state-trace PATH[:WEIGHT]` options (weights are automatically normalized):

```bash
grhsim --cc --threads 12x8 --top-module SimTop --Mdir obj_96t_guided \
  --state-trace coremark.grhsrc:0.45 \
  --state-trace microbench.grhsrc:0.35 \
  --state-trace linux50k.grhsrc:0.20 \
  --portable-scenarios 96 \
  --state-trace-phases 1024 \
  --state-trace-cold-floor 0.02 \
  SimTop.fir ...
```

With `--state-trace`, `--portable-scenarios N` requests correlated activity scenarios from the sampled transitions. The CLI defaults to 96 and accepts integers from 0 to 256. Use `--portable-scenarios 0` to disable them while keeping trace-guided placement. Direct callers of `grhsim-guide -source=bool-diff` can pass `-portable-scenarios=N` and default to 0.

When enabled, the inner island scheduler uses up to 48 evenly spaced scenarios and falls back to one deterministic cost estimate if fewer than two are available. Short traces can yield fewer scenarios than requested.

---

## 2. Basic Warm-Start Configuration & End-to-End Workflow

Warm-Start uses **two human-readable TSV files** plus one compiler-exported DAG JSON to eliminate hot-island load imbalance without shuffling island IDs.

### 2.1 Configuration File Schemas

#### A. Island Anchor File: `island-assign.tsv` (`#GrhIslandAssign01`)

Exported automatically by `--export-warmstart-meta DIR` (or `-gen-save-island-assign=PATH`):

```tsv
#GrhIslandAssign01
#islands 12
SimTop.soc.core.frontend.ftq.ptr	0
SimTop.soc.core.backend.rob.head	3
@OP:difftest_ram_read_0	11
```

- `#islands N` must match the active hierarchical island count.
- Regular rows map RTL state `operationSymbol` to `island_id` (`0 .. N-1`).
- `@OP:` / `@VAL:` / `@V:` rows anchor non-state roots (DPI calls, outputs).
- Any new/unmatched vertices after minor RTL edits are automatically placed onto the island with the highest incident hyperedge affinity.

#### B. Measured Profile File: `warmstart-profile.tsv` (`#GrhWarmStartProfile01`)

Generated automatically by `grhsim warmstart-profile` (or hand-editable):

```tsv
#GrhWarmStartProfile01
#islands 12
#workloads 3 0.450000 0.350000 0.200000
I	0	21450.000	20800.000	23100.000	118200.000	114500.000	126400.000
I	1	18320.000	17900.000	19400.000	98100.000	95200.000	103800.000
...
S	SimTop.soc.core.backend.rob.entry_0	142.500	118.000	165.200
S	SimTop.soc.core.memblock.lsq.ldq_0	210.300	195.400	244.100
```

- `#islands N`: must match active island count.
- `#workloads W w_0 ... w_{W-1}`: supports `1 <= W <= 8` workloads; weights are normalized automatically.
- `I` rows: `I <island_id> <p1_max_w0..w{W-1}> <task_sum_w0..w{W-1}>` — measured Phase-1 critical-path max ticks and total island task ticks per cycle.
- `S` rows: `S <state_symbol> <ticks_w0..w{W-1}>` — attributed per-cycle ticks per state symbol (unlisted states inherit residual island mass proportionally by node weight).

#### C. Compiler DAG Metadata: `warmstart-dag.json` (`grhsim-warmstart-dag-v1`)

Exported automatically alongside `island-assign.tsv` by `--export-warmstart-meta DIR` (or `-gen-emit-warmstart-dag=PATH`):

```json
{
  "schema": "grhsim-warmstart-dag-v1",
  "mode": 0,
  "islands": 12,
  "lanes_per_island": 8,
  "tasks": [
    {"island": 0, "task": 0, "preds": [], "written_states": ["SimTop..."]}
  ]
}
```

### 2.2 Complete 3-Step Warm-Start Workflow

#### Step 1: Pass-1 Build (Export Warm-Start Metadata)

```bash
grhsim --cc --threads 12x8 --top-module SimTop --Mdir obj_96t_p1 \
  --state-trace coremark.grhsrc:0.45 \
  --state-trace microbench.grhsrc:0.35 \
  --state-trace linux50k.grhsrc:0.20 \
  --export-warmstart-meta obj_96t_p1/ws_meta \
  SimTop.fir ...
```

This writes `obj_96t_p1/ws_meta/island-assign.tsv` and `obj_96t_p1/ws_meta/warmstart-dag.json`.

#### Step 2: Run Pass-1 Simulator with Built-in Task Calibration & Build Profile

Every `HierStateCutPlan` binary already includes low-overhead task & island `p1_max` profiling triggered via `RuntimeOptions::schedule.taskPath` or `+grhsim-task-cal=PATH`:

```bash
./emu_p1 -i coremark.bin   +grhsim-task-cal=cm_cal.json +grhsim-task-cal-warmup=5000 +grhsim-task-cal-stride=16
./emu_p1 -i microbench.bin +grhsim-task-cal=mb_cal.json +grhsim-task-cal-warmup=5000 +grhsim-task-cal-stride=16
./emu_p1 -i linux50k.bin   +grhsim-task-cal=lx_cal.json +grhsim-task-cal-warmup=5000 +grhsim-task-cal-stride=16

grhsim warmstart-profile \
  --dag obj_96t_p1/ws_meta/warmstart-dag.json \
  --runtime cm_cal.json:0.45 \
  --runtime mb_cal.json:0.35 \
  --runtime lx_cal.json:0.20 \
  --state-trace coremark.grhsrc \
  --state-trace microbench.grhsrc \
  --state-trace linux50k.grhsrc \
  -o obj_96t_p1/ws_meta/warmstart-profile.tsv
```

`grhsim warmstart-profile` propagates pure-combinational task ticks forward along the exact `preds` DAG to downstream state writers and outputs `#GrhWarmStartProfile01`. Passing `--state-trace` (either once shared across all workloads or once per `--runtime`) weights multi-writer tasks by measured per-state toggle activity (`GrhSrc01`/`GrhSrc02`) and per-state write-op mass (`written_weights` in `warmstart-dag.json`), avoiding over-attributing ticks to dead or cold registers.

#### Step 3: Pass-2 Build (Apply Warm-Start Anchor & Bounded Refinement)

```bash
grhsim --cc --threads 12x8 --top-module SimTop --Mdir obj_96t_p2 \
  --state-trace coremark.grhsrc:0.45 \
  --state-trace microbench.grhsrc:0.35 \
  --state-trace linux50k.grhsrc:0.20 \
  --warmstart-islands obj_96t_p1/ws_meta/island-assign.tsv \
  --warmstart-profile obj_96t_p1/ws_meta/warmstart-profile.tsv \
  --export-warmstart-meta obj_96t_p2/ws_meta \
  SimTop.fir ...
```

#### Optional Step 4: Second Feedback Round (Pass-2 -> Pass-3) for High Island Counts (e.g. 96T / 12x8)

Because each warm-start refinement pass enforces conservative trust-region caps on vertex moves, clone growth (`opRep`), and export growth, a single pass (`Pass-1 -> Pass-2`) typically eliminates all major skew on 4-to-8-island layouts (`32T`/`64T`) and roughly half the skew on larger 12-island (`96T`) layouts.

To converge a 12-island layout all the way down to `~1.06x` predicted max/mean island balance without relaxing trust-region safety guards, simply pass `--export-warmstart-meta obj_96t_p2/ws_meta` during Step 3 (shown above), profile `./emu_p2` with `+grhsim-task-cal=`, rebuild `obj_96t_p2/ws_meta/warmstart-profile.tsv` with `grhsim warmstart-profile`, and run one more build (`Pass-3`) pointing `--warmstart-islands` and `--warmstart-profile` at `obj_96t_p2/ws_meta/`.

Optional tuning flags (all bounded with safe defaults):
- `--warmstart-max-moves N` (default `8000`, range `0..200000`)
- `--warmstart-target-ratio-pct PCT` (default `106` = `1.06x`, range `100..200`)
- Direct pass options: `-gen-warmstart-max-oprep-growth=0.015`, `-gen-warmstart-max-export-growth=0.025`, `-gen-warmstart-max-rbits-growth=0.20`, `-gen-warmstart-allow-coloc=1`.
