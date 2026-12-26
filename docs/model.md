# Generate a model for your design

From the [GRHSIM checkout](../README.md#2-quick-start), use the accumulator in a separate output directory.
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

## Clocked SystemVerilog assertions

GRHSIM checks single-cycle, module-level `assert property` statements on
one explicit `posedge` or `negedge` of a one-bit signal. For example,

```systemverilog
check_valid: assert property (@(posedge clk) valid)
  else $fatal(1, "valid must be high");
check_ready: assert property (@(negedge clk) valid |-> ready);
```

The first check stops simulation if `valid` is low at a rising edge. The
second reports an error if `valid` is high and `ready` is low at the **same**
falling edge. An omitted failure action implies `$error`. An explicit
`else ;` does nothing. Pass and fail actions can use `$fatal`, `$error`,
`$warning`, `$info`, `$display` and `$write` with string or integer literals.
The optional verbosity argument to `$fatal` never makes failure a successful exit.

Drive and settle data with `eval()` before changing the clock. The check
uses the inputs visible to the edge evaluation and the register values
before clocked writes commit. Changing data and clock in one `eval()`
exposes the new data to the check. Keep the predicate independent of the
triggering clock, including combinational paths from that clock. GRHSIM
does not implement separate SystemVerilog Preponed and Reactive scheduling
regions.

Supported predicates include two-state integral expressions, bit selects,
comparisons and reductions. Combine single-cycle predicates with `not`,
`and`, `or`, `iff`, `implies`, `|->` or property `if` / `else`. Named
properties and sequences work when their expanded bodies fit this subset
and need no local state. For single-sample sequences, `##0`, `intersect`,
`within` and `throughout` require both operands to match on that edge.

**Review generation warnings before relying on a check.** For an unsupported
concurrent assertion, the frontend warns with the source location, label
when present and reason, then skips the whole statement including both
actions. Each frontend pass reports its skipped count. Coverage or deep
tracing can read the same sources twice. Syntax and elaboration errors
still fail generation.

Examples of skipped constructs include X/Z checks such as `^data !== 1'bx`,
`$isunknown`, history functions such as `$past`, cross-cycle delays, repetitions, `|=>`,
`disable iff` (including inherited defaults), procedural concurrent
assertions and actions that read live signals. A skipped check provides
no runtime protection.

## Large FIRRTL memories

FIRRTL `cmem`, `smem` and `mem` support indexed access to memories whose
total bit count exceeds the signed 32-bit limit. For example,
`cmem mem : UInt<64> [268435456]` declares 2 GiB of storage with a 28-bit
address and 64-bit data ports. Total state width uses a signed 64-bit
bit count. A packed value or individual access must still fit in a signed
32-bit bit count.

The generated model allocates dense storage on the host. Allow extra
memory for snapshots and [whole-array backdoor transfers](backdoor.md).
Run `make test-large-memory` to exercise the 2 GiB example. Add
`LARGE_MEM_ACCESS=1` to test both features with about 8 GiB of peak memory.

## Simulation threads

Choose the thread layout when generating the model. The default is one
simulation thread and the limit is 256. The `-j` option to Make controls
build jobs, not simulation threads.

| Option | Layout |
| --- | --- |
| `--threads 16` | Choose a layout for 16 threads using the CPUs available to the generator. |
| `--threads 1x8` | Use eight threads in one shared-cache group. |
| `--threads 2x8` | Use 16 threads in two groups of eight physical cores each. |

For `--threads N` on Linux, GRHSIM looks for the fewest L3 cache groups
that can each supply an equal share of the requested physical cores.
It falls back to one group if it cannot find a layout. To override
detection for `N > 1`, set `GRHSIM_CACHE_GROUPS` to a positive divisor
of `N`. If you generate and run on different machines, use `--threads GxC`
to specify the target's group count and cores per group explicitly.

At runtime on Linux, GRHSIM tries to pin simulation threads within the
process's allowed CPU set, preferring separate physical cores. Set
`GRHSIM_NO_PIN=1` when launching the simulator to disable pinning.

The default `--threads-dpi none` keeps stateful DPI calls serialized. Use
`--threads-dpi all` only when those calls can safely run concurrently.
For [backdoor access](backdoor.md), combine `--threads` with `--backdoor`
and access state from the host thread between completed `eval()` calls.

### Process checkpoints on Linux

For [LightSSS](xiangshan.md#lightsss-replay), the thread that constructed
the model calls `prepare_fork()` between completed evaluations. This joins
the model workers and restores the caller's CPU mask. Do not evaluate the
model, call into it from DPI or open a waveform during this interval.
After `fork()`, call `resume_after_fork()` once in the parent (also on
failure) and once in each child that resumes simulation. A sleeping
checkpoint can defer that call until wakeup. The single-threaded model
provides the same methods as no-ops.

The hooks do not reset simulation state or make other threads, external
devices or open file streams safe to clone. Quiesce all other workers
before forking. Open a new FST in the replaying child only.

## Use a file list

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

## Link a C++ testbench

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

## Read and write internal state

Enable `--backdoor` when generating the model. The [backdoor guide](backdoor.md)
shows how to find state IDs, read and write registers between evaluations,
and handle wide values and arrays.

## Save and restore snapshots

For standalone checkpoints, add `--snapshot` to generate
`save_snapshot(write)` and `load_snapshot(read)`. The public header
defines the callback signatures.
For whole-system checkpoints, use the [DiffTest commands](xiangshan.md#save-and-resume-coremark).
