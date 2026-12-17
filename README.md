# GRHSIM

GRHSIM uses [Wolvrix](https://github.com/Wolf-Tungsten/wolvrix) to turn
mixed FIRRTL, SystemVerilog and Verilog designs into two-state C++20 models.

[Run the example](#run-a-mixed-language-example) ·
[Simulate XiangShan](#run-xiangshan-with-difftest) ·
[Compare CoreMark results](#xiangshan-coremark-results)

## Install

On Ubuntu 24.04 LTS, install the dependencies and build GRHSIM.

```sh
sudo apt update
sudo apt install -y bash git ca-certificates build-essential cmake pkg-config clang \
    python3 python3-venv python3-pip python3-dev zlib1g-dev libhwloc-dev

git clone https://github.com/Wolf-Tungsten/grhsim.git
cd grhsim
./install.sh
export GRHSIM_HOME="$PWD"
export PATH="$GRHSIM_HOME/bin:$PATH"
grhsim --version
```

## Run a mixed-language example

```sh
make example
```

The [FIRRTL accumulator](example/Accumulator.fir) uses a
[SystemVerilog adder](example/Adder.sv). The [C++ testbench](example/tb.cpp)
drives reset and three additions. The 8-bit total wraps on the last step,
giving `0 → 3 → 10 → 4`.

## Generate a model for your design

Pass the top and its external module implementations together.

```sh
grhsim --top-module SimTop --Mdir build/model SimTop.fir SimJTAG.v
make -C build/model -j8
```

Link the generated library into your C++ testbench. Call `dut.init()` once
and `dut.eval()` after each input or clock change. See `grhsim --help` for
file lists, include paths and other options.

## Capture waveforms and save model state

When generating a model, add `--trace-fst` to record waveforms on demand
or `--snapshot` to save and resume a simulation. You can use both together.

## Run XiangShan with DiffTest

XiangShan `684c8f07ad` pins DiffTest `ec40af2d88`. We tested this pair
with Wolvrix `a6159c6fdb` and Clang 22.1.2.

With a JDK, Mill and the other XiangShan dependencies installed, run
CoreMark against NEMU.

```sh
cd "$GRHSIM_HOME/.."
git clone --branch dev-kmhv2sting-grhsim https://github.com/OpenXiangShan/XiangShan.git
cd XiangShan
git checkout 684c8f07ad
export NOOP_HOME="$PWD"
make init
make emu GRHSIM=1 -j8

image=ready-to-run/coremark-2-iteration.bin
ref=ready-to-run/riscv64-nemu-interpreter-so
./build/emu -i "$image" --diff "$ref" -b 0 -e 0
```

Look for `Difftest enabled.` and `HIT GOOD TRAP`.

To record cycles 10,000 through 10,003 in `build/coremark.fst`, rerun
CoreMark with `--dump-wave`.

```sh
./build/emu -i "$image" --diff "$ref" -b 10000 -e 10003 \
    --dump-wave --wave-path="$PWD/build/coremark.fst"
```

## XiangShan CoreMark results

### Functional comparison

**GRHSIM matched Verilator exactly.** All 493,499 DiffTest commit records
were byte-for-byte identical across the full CoreMark run.

**GSIM diverged on the first timer read.** GSIM `4ffac766` omitted XiangShan's
RTC clock divider (÷100). The first `mtime` read returned 2,082 in GSIM
and 18 in both GRHSIM and Verilator.

| Simulator | Commit trace vs. Verilator | Commit records | Instructions | Guest cycles | Guest time (ms) |
| --- | --- | ---: | ---: | ---: | ---: |
| Verilator | Reference | 493,499 | 663,692 | 302,645 | 2,515 |
| GRHSIM | **Exact match** | 493,499 | 663,692 | 302,645 | 2,515 |
| GSIM | **Mismatch** | 493,554 | 663,764 | 302,785 | 251,417 |

All three ran the same single-core Kunminghu V2 configuration, passed NEMU
DiffTest, reached `HIT GOOD TRAP` and reported identical CoreMark CRCs.

### Simulation performance

GRHSIM delivered **1.501× the aggregate throughput of GSIM**. Rates use
guest cycles per second of host wall time, independent of the guest timer.

| Simulator | Per process (kHz) | Aggregate (kHz) | Batch wall time (s) |
| --- | ---: | ---: | ---: |
| GRHSIM | 7.382 | 58.417 | 41.45 |
| GSIM | 4.933 | 38.914 | 62.25 |

These are medians of three batches per simulator, each running eight
independent CoreMark processes on the V-Cache CCD of a Ryzen 9 7950X3D.
Both builds used independent LLVM PGO training and ran with NEMU enabled.
GRHSIM included waveform and snapshot support, both idle during timing.
