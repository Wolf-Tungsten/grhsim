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

## Simulation threads

Pass `--threads N` to generate a model with 1 to 256 simulation threads
(default 1). For example, add `--threads 4 --backdoor` to the command above
to enable state access on a four-thread model. Access state between completed
`eval()` calls from the host thread.

The default `--threads-dpi none` keeps stateful DPI calls serialized. Use
`--threads-dpi all` only when those calls can safely run concurrently.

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

Add `--backdoor` when generating a model to get six C++ methods and a
`backdoor-index.tsv` file in the model directory. The option defaults to off.

```sh
grhsim --backdoor --top-module Accumulator --Mdir build/access \
    example/Accumulator.fir example/Adder.sv
make -C build/access -j4
```

The example has one register. Its index row gives `Accumulator.value` ID 0,
kind `logic`, width 8 and `total_words=1`. With the clock low, set the running
total to 42 and resume simulation.

```cpp
#include "grhsim_Accumulator.hpp"
#include <cstdint>

int main() {
    GrhSIM_Accumulator dut;
    using Status = GrhSIM_Accumulator::BackdoorStatus;
    dut.init();
    dut.clock = false;
    dut.eval();
    std::uint64_t words[]{42};
    if (dut.backdoor_write_logic(0, words) != Status::ok) return 1;
    words[0] = 0;
    if (dut.backdoor_read_logic(0, words) != Status::ok || words[0] != 42) return 1;
    dut.eval();
    return dut.total == 42 ? 0 : 1;
}
```

Use the index from the same build. It lists the registers and latches that
retain storage after optimization. An intact array has one row. If the
optimizer split it into scalar registers, look up the individual rows.
Match `path` and use `operation_id` to disambiguate repeated names. Pass the
resulting `std::uint32_t state_id` as the first argument to each method.
IDs can change on regeneration. For automated checks, `manifest.json` gives
`backdoor_index`, `backdoor_schema` (`grhsim-backdoor-v1`), `backdoor_states`
and `backdoor_index_fnv1a64` (a decimal string computed over all file bytes,
including the header). Split fields on tabs before decoding `\\`, `\t`,
`\r` and `\n`.

| TSV `value_kind` | Read method and second argument | Write method and second argument |
| --- | --- | --- |
| `logic` | `backdoor_read_logic`, `std::span<std::uint64_t>` | `backdoor_write_logic`, `std::span<const std::uint64_t>` |
| `real` | `backdoor_read_real`, `double&` | `backdoor_write_real`, `double` |
| `string` | `backdoor_read_string`, `std::string&` | `backdoor_write_string`, `std::string_view` |

Each call transfers a whole state. For logic, allocate exactly `total_words`
words. Walk the dimensions in `shape` in row-major order. Each element takes
`words_per_leaf = ceil(leaf_width / 64)` consecutive words, least significant
word first. Unused high bits in the last word of each element read as zero
and are ignored on write, including for signed values. For example, a
`[2,3]` array of 130-bit elements needs 18 words. Element `[1][2]` uses
words 15, 16 and 17, with only the low two bits valid in word 17.
Real and string values are scalars. String writes copy the supplied length,
including embedded NULs.

Access one model serially after `eval()` returns successfully. Each successful
write is immediately visible to reads and schedules a full reevaluation.
Call `eval()` again to refresh outputs and sample edges, even if inputs have
not changed. Multiple writes before that call leave the last value in effect.
The methods return `BackdoorStatus::ok` on success. Errors return
`wrong_phase`, `invalid_state_id`, `wrong_type` or `wrong_word_count`
without changing the state or the read destination. Call `eval()` again
after reinitializing the model.

## Save and restore snapshots

For standalone checkpoints, add `--snapshot` to generate
`save_snapshot(write)` and `load_snapshot(read)`. The public header
defines the callback signatures.
For whole-system checkpoints, use the [DiffTest commands](xiangshan.md#save-and-resume-coremark).
