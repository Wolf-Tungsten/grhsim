# GRHSIM Evolution

Without an Evolution database, GRHSIM uses its built-in Zen 4 cost estimates.
No separate CPU weights or calibration tools are required. Evolution combines
state activity with task timings from the machine running the workload.
For a nightly workflow, collect on earlier revisions and publish one database
per design and host family. Developers use it at generation time and build
the current revision once. They need no training run on the current RTL.

## Collect, combine and use

1. Add `--collect-evolution-db` to the normal offline GRHSIM generation
   command. Build the two-state model and run the usual workload. Each model
   instance writes one `<Top>-<unique>.grhsim.evolution.slice.db` next to
   the real executable on normal destruction. No runtime options are required.
2. Pass directories or individual slices to `grhsim-evolution`. It searches recursively,
   deduplicates captures and writes `<Top>.grhsim.evolution.db` in the
   working directory. Use `-o NAME.grhsim.evolution.db` for a fresh path.
3. Pass only the combined file to the developer's generation command. Keep
   normal HDL inputs, defines, layers and harness options in both builds.
   The resulting executable runs without the database or collector.

### Try the bundled example

From a [source build](../README.md), use a fresh directory for each model.
The `example` target generates, builds and runs the Accumulator testbench.
This small example uses the same RTL on both sides to demonstrate the file
flow. In CI the two commands can run on different revisions.

```sh
make example EXAMPLE_DIR=build/nightly \
  GRHSIM_BIN="$PWD/bin/grhsim --threads 4x2 --collect-evolution-db"
bin/grhsim-evolution build/nightly -o build/Accumulator.grhsim.evolution.db
bin/grhsim-evolution inspect --summary build/Accumulator.grhsim.evolution.db
make example EXAMPLE_DIR=build/today \
  GRHSIM_BIN="$PWD/bin/grhsim --threads 4x2 --evolution-db $PWD/build/Accumulator.grhsim.evolution.db"
```

### Run a nightly collection

Start with `--collect-evolution-db` alone. Once you have a published database,
you can also pass `--evolution-db previous/SimTop.grhsim.evolution.db` on
that same generation command. The previous database guides the collecting
model. Only the slices you give to the aggregation command contribute
directly to its output.

For large designs, limit collection to windows. This [XiangShan](xiangshan.md)
example assumes two collecting executables, a prepared workload and NEMU.
Run from the XiangShan checkout. DiffTest forwards the plusargs after `--`.

```sh
for model in nightly/a nightly/b; do
  "$model/emu" -i ready-to-run/coremark-2-iteration.bin \
    --diff ready-to-run/riscv64-nemu-interpreter-so -- \
    +grhsim-evolution-start=20000 +grhsim-evolution-length=150064 \
    +grhsim-evolution-window=64 +grhsim-evolution-stride=10000 || exit 1
done
grhsim-evolution nightly/a nightly/b -o SimTop.grhsim.evolution.db
grhsim-evolution inspect --summary SimTop.grhsim.evolution.db
```

With a long enough run this takes 16 windows of 64 evaluations each.
Check the workload results before publishing. Give developers only
`SimTop.grhsim.evolution.db`. They add `--evolution-db /path/to/SimTop.grhsim.evolution.db`
to their usual GRHSIM command and run the resulting executable normally.

### Optional emu controls

By default the collector records every evaluation, including reset. All counts
refer to zero-based calls to `eval()`. A guest cycle may involve several calls.
Change the following options between runs of the same collecting executable.

| Plusarg | Behavior |
|---|---|
| `+grhsim-evolution-dir=DIR` | Create the directory if needed and generate a unique filename there. |
| `+grhsim-evolution-output=FILE` | Choose a fresh file ending in `.grhsim.evolution.slice.db`. Mutually exclusive with `dir`. |
| `+grhsim-evolution-start=N` | Skip the first N evaluations. Default 0. |
| `+grhsim-evolution-length=N` | Span N evaluations from start, including gaps. Default 0 continues to exit. |
| `+grhsim-evolution-window=N` | Record N consecutive evaluations per window, 1 to 64. Default 64, or 1 if only stride is set. |
| `+grhsim-evolution-stride=N` | Distance between window starts, at least window and at most 4294967295. Defaults to window. |
| `+grhsim-evolution-disable` | Skip collection for this invocation. |

```sh
./emu -i coremark.bin +grhsim-evolution-dir=nightly/coremark \
  +grhsim-evolution-start=10 +grhsim-evolution-length=22 \
  +grhsim-evolution-window=4 +grhsim-evolution-stride=10
```

This records evals 10–13, 20–23 and 30–31, ten in total. A stride can repeatedly select one clock phase,
so include both phases when profiling clocked logic. A range with no samples
produces no file. Paths supplied at runtime are relative to the working
directory. Use unique automatic names for concurrent runs.

Scanning the state arrays can slow down the workers whose costs we want to
measure. For a bounded capture spanning at least one stride, with a gap of
at least 256 evals between windows, the collector times tasks in the gaps.
It skips the first 128 evals after each window, then times one in every
16 eligible invocations until the next window or the end of the range.
Activity and replay still use the requested windows. Other captures time
tasks inside the windows. Use `grhsim-evolution inspect --summary` on the
slice to see whether gap timing was selected.

The collecting model reads process plusargs on Linux and accepts them through
`RuntimeOptions.plusargs` too. Conflicting values are errors. The collector
requires procfs, `libsqlite3.so.0` with JSON support, and a writable destination
supporting hard links. It streams windows to a private staging directory, then
publishes the finished database without overwriting existing files. Killed
processes may leave hidden staging directories, which the optimizer skips.
Archive only successful runs. Allow disk space and runtime for full collection.
Each slice supports up to 4,294,967,295 sampled evals per run.

### Reading the databases

Use `grhsim-evolution inspect --summary FILE` for an index summary without decoding replay data, or omit `--summary`
for JSON. Both files are SQLite databases. Open them read-only. Start with these
queries on newly generated databases of either kind.

```sql
SELECT * FROM overview;
SELECT name, width_bits, sampled_evals, toggle_rate, nonzero_rate
FROM state_activity ORDER BY toggle_rate DESC LIMIT 10;
```

Rates are fractions of valid sampled evals in which a state changed or was
nonzero. Untracked states have NULL rates. These are whole-state events.

| Database | Tables and views |
|---|---|
| Slice v1 | `manifest` stores the top, execution CPU model, source identity, optional Git revision and FIRRTL hashes. `sampling` gives the requested range, actual exclusive end and sample count. `overview` joins these with state and window counts. |
| Slice v1 | `symbol` and `stat` feed `state_activity`. `replay_window` stores sequence number, first eval, length and binary replay data. `attachment` holds the optional assignment, DAG and timing. `task_cost` shows calls, ticks and ticks per call. |
| Aggregate v1 | `overview` shows content identity and coverage. `capture_summary` lists source revisions, sampling parameters, sampled evals and retained windows. `state_activity` gives per-capture rates. `state_summary` pools raw counters by name and shape. |
| Aggregate v1 with fitted costs | `state_cost` shows relative work and, when available, access coefficients. `timing_sources` lists source revisions and evidence hashes. |

```sql
-- A slice
SELECT seq, start_eval, evals FROM replay_window ORDER BY seq LIMIT 10;
SELECT * FROM task_cost ORDER BY ticks DESC LIMIT 10;
-- An aggregate
SELECT revision, sampled_evals, replay_windows FROM capture_summary;
SELECT name, work_percent FROM state_cost ORDER BY work_percent DESC LIMIT 10;
```

Each invocation combines one top. Group compatible hosts and configurations.
The optimizer uses all counters and selects at most 16 evenly spaced replay
windows per capture, including the first and last. The extracted capture has
a 1 GiB limit. Keep slices for re-extraction. Duplicate extracted activity
and repeated timing count once.

### What the optimizer learns

- Activity counts cover every sampled eval. Arrays up to 4 KiB have full
  snapshots. Arrays over 4 KiB and up to 64 KiB have hash-based activity
  counts. Larger arrays are marked missing.
- Eligible hierarchical two-state builds with at least four groups also
  measure task costs. Timing is attributed to logical states using the
  dependency graph and ownership data. This captures host-specific behavior
  without assigning the next build the old task IDs. A slice without usable
  timing contributes activity alone.
- The `source` table stores input hashes. `provenance` links each capture
  to its source, execution CPU and optional timing digest. The CPU model
  comes from the execution host's Linux cpuinfo when available. It is a
  label for inspection. Combining different CPUs pools their timings.
  Collect separate databases for distinct host environments.
- At generation, GRHSIM first matches state names and shapes. It can also
  match unique hierarchy suffixes across revisions. Ambiguous matches
  are skipped. Check `evolution-match.json` in the model directory for
  coverage. Fitted costs require at least 90% of the fitted mass to match.
  With no usable matches the static guide takes over.

The Evolution v1 databases accept Evolution slices only. Keep both kinds of
database outside Git. The ordinary deployment executable needs no SQLite
runtime for Evolution.
