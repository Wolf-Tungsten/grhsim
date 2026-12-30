---
name: grhsim
description: Generate and run GRHSIM C++ models from FIRRTL, SystemVerilog or Verilog, integrate C++ or UVM testbenches, track X/Z, read and write state with backdoor access, debug FST waveforms, review coverage, or run XiangShan CoreMark with DiffTest.
---

# Use GRHSIM

## Identify the workflow

- Resolve the launcher with `command -v grhsim`. Check `grhsim --version`
  and `grhsim --help`. Use `grhsim --skill-path` to locate this file for
  the active installation. Resolve guide links relative to this file.
  If the environment is missing, follow [installation](../../README.md#1-install).
- Look for the project's existing simulation target, top, source list,
  defines, testbench, expected result and working directory. Reuse them.
  For an existing GRHSIM coverage file, skip generation and go straight to review.
- In a source checkout, run `make example` and `make example-debug` to
  check simulation, waveforms and coverage. With a wheel, use the bundled
  examples in a fresh writable directory and follow the steps below.
  The accumulator testbench should print totals 0, 3, 10 and 4.

```sh
skill=$(grhsim --skill-path)
cp -R "$(dirname "$skill")/../../example" .
```

## Choose the simulation mode

- For a [UVM testbench](../../docs/uvm.md), check `UVM_CORE/src/uvm_pkg.sv`
  and use `grhsim --uvm --top tb --dut tb.dut -F inputs.f --run`. Replace
  the example names with the testbench top and elaborated DUT instance path.
  Add `--trace-fst --coverage` for DUT waveforms, RTL coverage and testbench
  bin counts in `--Mdir`. Use `simv --debug-dir DIR` to separate reruns.
  The DUT boundary is two-state. Check UVM errors and fatals.
- For [four-state RTL](../../docs/four-state.md), pass `--logic-domain 4state`
  and drive both value and `__bval` fields. Otherwise use the default two-state model.

## Build and run

Pass the top and the implementations of external modules together.
Use `-F` for paths relative to the list and `-f` for paths relative to
the working directory. Preserve input order, include paths and defines.
Give each top and configuration a separate output directory.
For repeated `--cc` generation, use `--incr` from the first invocation
and keep the same `--Mdir`. Its private `.grhsim-incr/` includes source
copies. Do not share it or run concurrent writers. Build the resulting
model as usual; these checkpoints do not cache C++ object files.

```sh
grhsim --top-module Accumulator --Mdir build/model example/Accumulator.fir example/Adder.sv
make -C build/model -j4
```

This builds a static archive. Follow the [testbench recipe](../../docs/model.md#link-a-c-testbench)
to link and run it. Read the generated public header for port types.
Call `init()` once, apply reset and drive inputs before evaluation.
Evaluate each clock phase once. Check outputs against the testbench
expectations and report the first mismatch with its cycle and inputs.

For [XiangShan](../../docs/xiangshan.md), follow the pinned DiffTest setup.
Keep mixed and split SV builds separate. Check the trap, DiffTest result
and guest counts before comparing throughput.

## Access internal state

Follow the [backdoor guide](../../docs/backdoor.md). Generate with `--backdoor`
and resolve IDs from the same build's `backdoor-index.tsv` before the simulation loop.
Check each status. Access the model serially from the host after `eval()` returns,
even with multiple simulation threads. After writes, evaluate again to refresh outputs.

## Observe a failure

- For [waveforms](../../docs/waveform.md), start with a short window.
  For both source and wheel installs, use `grhsim --cflags` when compiling
  and put `grhsim --ldflags` after the model archive when linking.
  Both use system zlib (`zlib1g-dev` on Ubuntu).
  See the [standalone Makefile](../../docs/waveform.md#standalone-makefile).
  Use `--trace-fst` for ports and state, `--trace-level default` for named
  internals or `--trace-level all` for private names too. Quote
  `--trace-match 'adder.*'` paths below the top. Dump after evaluation
  with increasing timestamps. Close the waveform before inspecting it.
- For [coverage](../../docs/coverage.md), generate with `--coverage`.
  Limit large designs with `--coverage-module 'Core*'` using module names.
  Use instance paths for explicit FSM domains such as `--fsm u.phase=0,1,2`.
  Construct the generated `Debug` observer after initialization.
  Replace `dut.eval()` with `debug.eval()` on measured steps. Calling both
  advances the model twice. Write a separate `debug.write_coverage("run.dat")`
  file per test.
- Check `debug-unavailable.tsv` for missing points. For discarded deterministic
  registers, try `--debug-history` and step the observer from reset.

## Review coverage

```sh
grhsim-coverage --json coverage.json run.dat
python3 -c 'import json; print([f["path"] for f in json.load(open("coverage.json"))["files"] if f["uncovered_lines"]])'
```

Merge only runs of the same model by passing multiple input files.
Read the [JSON field definitions](../../docs/coverage.md#review-uncovered-lines-in-json).
Check `minimum_hits` and `unavailable` before interpreting percentages.
Match each missed line to the corresponding source revision. Inspect
`branches[]` with `covered == false` separately, including on hit lines.
Review zero-hit states and requested arcs. Use `--expect-arc` for known
legal transitions. Report file, line, guarding condition and a stimulus
that could exercise it. Separate reconstruction gaps from test gaps.
