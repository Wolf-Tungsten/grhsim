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

Use Clang with C++20 and `_BitInt` support. The generated Makefile defaults
to `clang++`; override `CXX` only to select another Clang installation.
ProgSynth uses AVX-512 kernels only when the runtime compilation target
enables F, BW, VL, DQ and VBMI. Otherwise it uses fallback code. When
building for another host, target that host rather than using `-march=native`.

| For a top named `Accumulator` | Use in your testbench |
| --- | --- |
| `grhsim_Accumulator.hpp` | Include this header and add the model directory to the include path. |
| `GrhSIM_Accumulator` | Construct the model and call `init()` once. |
| `libgrhsim_Accumulator.a` | Link this archive after the testbench objects. |

The testbench drives the input ports, including reset and clock. For the
accumulator, set `dut.data` and `dut.reset`, drive `dut.clock` low and call
`dut.eval()`. Drive the clock high, call `dut.eval()` again and read
`dut.total`.

## FIRRTL with inline SV

`--cc` reads inline SV directly from FIRRTL. `circt.FullResetAnnotation`
(`resetType: "async"` or `"sync"`), the legacy
`sifive.enterprise.firrtl.FullAsyncResetAnnotation`, and the exclusion
annotations `circt.ExcludeFromFullResetAnnotation` and
`sifive.enterprise.firrtl.IgnoreFullAsyncResetAnnotation` constrain reset
inference, inject missing zero resets, fold synchronous `regreset` under
asynchronous full reset, and propagate full-reset ports through non-excluded
child modules. Run `make test-full-reset` to exercise these annotations. Same-name inline files with
conditional guards must yield identical tokens under the selected defines.
Straight-line automatic integral functions can use local blocking assignments,
`$signed`, `$unsigned` and a final return value. Run `make test-inline` for
the mixed-language regression.

## Runtime plusargs

For `--cc`, pass simulation arguments to the generated C++ model, **not**
to the generator. This works for SystemVerilog modules and inline Verilog
black boxes in FIRRTL. For example:

```cpp
GrhSIM_top::RuntimeOptions options;
options.plusargs.assign(argv + 1, argv + argc);
GrhSIM_top dut(options);
dut.init();
```

Alternatively set `options.plusargs = {"+verbose", "+limit=120"};`.
The constructor copies the arguments. Each `init()` uses the same copy;
simultaneous instances can use different arguments. The default constructor
supplies none. No environment variables, global argument list, or SVVM
process are needed.

```systemverilog
logic [31:0] limit;
initial if (!$value$plusargs("limit=%d", limit)) limit = 19;
wire verbose = $test$plusargs("verbose");
```

Matching is case-sensitive and uses the first argument starting with `+`
and the requested prefix. For example, `+verbose_extra` matches `verbose`.
On a miss both functions return 0 and the destination is unchanged. On a
match they return 1. In the example, `./sim +limit=120` sets `limit` to 120;
`./sim` sets it to 19.

Use constant strings or parameters, one trailing conversion, and a whole
module variable for the destination. Integer formats are `%b`, `%o`, `%d`,
`%h` and `%x`; values are truncated to the destination width. Use `%s` for
strings or packed bytes and `%e`, `%f` or `%g` for real values in two-state
models. Use numeric digits, not X/Z, in runtime numbers. Malformed numeric
payloads yield zero, not a missing argument.

The compiled frontend handles direct initial reads, literal defaults,
simple plusarg-guarded initial assignments and ordinary combinational
and clocked reads. It does not interpret arbitrary time-zero programs,
nested initial plusarg conditions or dynamic formats. Run `make test-plusargs`
to exercise both frontends.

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

For `--threads N` on Linux, GRHSIM uses the generator's CPU affinity,
enumerates unified L3 caches and counts each physical core once, even with
SMT. It chooses the fewest groups (up to 64) that can each supply an equal
share of the requested cores. Incomplete or inconsistent metadata, or no
equal fit, yields a flat `1xN` plan with a diagnostic. This preserves the
thread count. Use an explicit `--threads GxC` to bypass detection when
generating for another machine. Explicit layouts support at most 64 groups
and 256 threads in total. An explicit `1x16` stays flat. The generator
ignores `GRHSIM_CACHE_GROUPS`; use `--threads 2x8` instead of setting it to
`2` alongside `--threads 16`.

The model stores the layout, not CPU IDs. At startup on Linux the pool
takes CPUs from its current affinity mask, preferring complete L3 groups
in ascending order of their first allowed CPU, then remaining physical
cores, then SMT siblings. It pins the caller and each worker to one CPU.
It does **not** check CPU load. Use different `taskset -c` masks to isolate
concurrent runs. With too few allowed CPUs, it skips pinning. If the layout
or binding cannot be verified, physical locality optimizations are disabled
without repartitioning.

The generated model reads no environment variables. The default constructor
uses the generated plan. To override runtime policy for a single instance,
pass options at construction, before memory allocation and worker startup:

```cpp
GrhSIM_top::RuntimeOptions options;
options.schedule.pin = false;
options.schedule.topologyDebug = true;
GrhSIM_top model(options);
model.init();
```

The topology report goes to stderr (`-1` means a failed binding). Options
are copied, not shared between models. They do not change the generated
thread count, cache groups, or compiled instrumentation.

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
