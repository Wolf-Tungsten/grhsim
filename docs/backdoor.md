# Backdoor state access

Use `--backdoor` to inspect a register, inject a value or seed a memory
from a C++ testbench. GRHSIM v0.3.0 and later can generate six access methods
and a `backdoor-index.tsv` file. The option is off by default. To observe
combinational signals over time, see [waveforms](waveform.md).

## Set a register and resume simulation

This example sets the accumulator to 42, checks the stored value, then
adds 3 on the next rising edge. Start in the [source checkout](../README.md#1-install).
With a wheel, start in an empty writable directory and copy the example first.

```sh
cp -R "$(dirname "$(grhsim --skill-path)")/../../example" .
```

Generate the model and look up the register in its index. The example uses
four simulation threads. Omit `--threads 4` to use one.

```sh
grhsim --backdoor --threads 4 --top-module Accumulator --Mdir build/access \
    example/Accumulator.fir example/Adder.sv
make -C build/access -j4
awk -F '\t' 'NR == 1 || $3 == "Accumulator.value"' build/access/backdoor-index.tsv
```

The example has just one register. Check that `Accumulator.value` has
`state_id=0`, `value_kind=logic`, `value_width=8` and `total_words=1`.
Save this testbench as `build/access/check.cpp`.

```cpp
#include "grhsim_Accumulator.hpp"
#include <cstdint>
#include <cstdio>

int main() {
    using Model = GrhSIM_Accumulator;
    using Status = Model::BackdoorStatus;
    constexpr std::uint32_t value_id = 0;  // From this model's index.
    Model dut;
    dut.init();
    dut.reset = false;
    dut.clock = false;
    dut.data = 3;
    dut.eval();

    std::uint64_t words[]{42};
    if (dut.backdoor_write_logic(value_id, words) != Status::ok) return 1;
    words[0] = 0;
    if (dut.backdoor_read_logic(value_id, words) != Status::ok || words[0] != 42) return 2;

    dut.eval();  // Refresh outputs while the clock is still low.
    if (dut.total != 42) return 3;
    dut.clock = true;
    dut.eval();
    std::printf("total=%u\n", unsigned(dut.total));
    return dut.total == 45 ? 0 : 4;
}
```

Build and run the testbench. It should print `total=45`.

```sh
clang++ -std=c++20 -pthread -Ibuild/access build/access/check.cpp \
    build/access/libgrhsim_Accumulator.a -o build/access/check
./build/access/check
```

## Find a state ID

Use the index from the **same model build**. IDs can change on regeneration.
The index lists registers and latches that retain storage after optimization.
An intact array has one row. If optimization split it into scalar registers,
look up the individual rows.

1. Split each row on tabs, then decode `\\`, `\t`, `\r` and `\n` in the fields.
2. Match the full `path`. Check `graph` and `operation_id` to disambiguate
   repeated names. Reject missing or ambiguous matches.
3. Cache the first column, `state_id`, as a `std::uint32_t`. Choose the method
   from `value_kind` and size logic buffers from `total_words`.

For automated checks, `manifest.json` records `backdoor_index`,
`backdoor_schema` (`grhsim-backdoor-v1`), `backdoor_states` and
`backdoor_index_fnv1a64`. The last field is a decimal string for the FNV-1a
64-bit hash of all index bytes, including the header.

## Choose a method and buffer

All methods take a state ID first and the argument shown below second.
Reads fill caller-owned storage. Writes copy values into the model.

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

To change a single memory element, read the whole array, update just that
element's words, then write the entire buffer back before the next evaluation.

## When to access state

- Call `eval()` successfully after `init()` and after every reinitialization.
  Use one host thread to access the model between evaluations, even with
  [multiple simulation threads](model.md#simulation-threads).
- A read alone requires no extra evaluation. After a successful write,
  another backdoor read sees the new value immediately. Repeated writes to
  one state before the next evaluation leave the last value in effect.
- A successful write schedules a full reevaluation. Call `eval()` again
  to refresh outputs and sample edges, even if inputs have stayed constant.
  Hold the clock steady for this call if you want to inspect the result
  before advancing the clock. Subsequent RTL updates can overwrite the value.

Every method returns the generated model's `BackdoorStatus`. Check for
`ok` before consuming a result. A failed call preserves both the model
state and the read destination.

| Status | What to check |
| --- | --- |
| `wrong_phase` | Wait for a successful evaluation after initialization. |
| `invalid_state_id` | Resolve the ID from this build's index. |
| `wrong_type` | Match the method to `value_kind`. |
| `wrong_word_count` | Pass exactly `total_words` 64-bit words for logic. |

## Sample several registers

Resolve paths once before simulation. For example, pass a list of IDs for
one-word logic registers and a same-length output buffer to this helper.
Call it after the falling-edge evaluation every 1,000 cycles. Check the
return value before using the buffer. An error can leave earlier samples
in the buffer.

```cpp
#include <cstdint>
#include <span>

template<class Model>
bool sample(Model& dut, std::span<const std::uint32_t> ids,
            std::span<std::uint64_t> values) {
    if (ids.size() != values.size()) return false;
    for (std::size_t i = 0; i < ids.size(); ++i) {
        if (dut.backdoor_read_logic(ids[i], values.subspan(i, 1))
            != Model::BackdoorStatus::ok) return false;
    }
    return true;
}
```

### Example cost on Kunminghu V3

In a separate run using the [CoreMark setup](benchmarks.md) with eight threads,
large pages and no PGO or BOLT, each configuration ran three times on a
Ryzen 9 7950X3D. The table reports mean throughput. The test used cached IDs
and checked every read. The four registers were `mcycle`, `minstret`, the ROB
timer and a load unit timer.

| Configuration | Reads per run | Mean kHz | Change from disabled |
| --- | ---: | ---: | ---: |
| Disabled | 0 | 22.116 | — |
| Enabled, no reads | 0 | 22.156 | +0.18% |
| Four registers every 1,000 cycles | 1,188 | 22.189 | +0.33% |
| One register every cycle | 297,574 | 22.077 | −0.18% |
| Four registers every cycle | 1,190,296 | 22.029 | −0.39% |

The differences were within run-to-run variation. These measurements cover
reads of 64-bit registers only. Writes trigger reevaluation, and large array
transfers move more data per call.
