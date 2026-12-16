# GRHSIM

GRHSIM uses [Wolvrix](https://github.com/Wolf-Tungsten/wolvrix) to turn
FIRRTL, SystemVerilog and Verilog into a
two-state C++20 simulation model. Pass the sources together, including any
Verilog implementations of FIRRTL external modules. GRHSIM resolves the
hierarchy and generates a C++ class and a Makefile.

You can [drive the model from C++](#run-a-mixed-language-example) or
[run XiangShan with DiffTest](#run-xiangshan-with-difftest).

## TODO

- [ ] Support waveform capture in DiffTest.
- [ ] Support saving and restoring snapshots in DiffTest.
- [ ] Support multithreaded simulation.

## Install

### Prerequisites

- A little-endian Linux host with Bash and Git
- GNU Make, CMake 3.26 or newer and `pkg-config`
- Clang (`clang` and `clang++`) with `_BitInt` support and a C++20 standard library
- Python 3.9 or newer with `venv`, pip and Python development headers
- Development headers and libraries for zlib and hwloc
- Network access to download Git submodules and build dependencies during installation

On Ubuntu 24.04 LTS, install the prerequisites with APT.

```sh
sudo apt update
sudo apt install -y bash git ca-certificates build-essential cmake pkg-config clang \
    python3 python3-venv python3-pip python3-dev zlib1g-dev libhwloc-dev
```

Ubuntu 24.04 provides Clang 18 by default. For large designs, the compiler
must support the widest `_BitInt` used by the generated model. We tested
XiangShan with Clang 22.1.2, Python 3.12 and CMake 3.28. To use a separate
Clang installation, put its `bin` directory first on `PATH` before building
GRHSIM and the model.

### Install and verify GRHSIM

```sh
git clone https://github.com/Wolf-Tungsten/grhsim.git
cd grhsim
./install.sh
export GRHSIM_HOME="$PWD"
export PATH="$GRHSIM_HOME/bin:$PATH"

grhsim --version
grhsim --help
make test
```

`install.sh` initializes the pinned submodules recursively, builds Wolvrix
and installs its Python bindings into `build/venv`. The launcher finds this
environment relative to its own location. Keep the checkout in place.
You can run `grhsim` from any directory without activating the environment.

For future shells, put the two `export` lines in your shell profile, replacing
`$PWD` with the absolute path to the checkout. After updating the checkout,
rerun `./install.sh` to rebuild the pinned Wolvrix version.

`make test` generates and builds a small mixed-language model, then checks
all 256 input values. A successful run exits with status 0.

## Run a mixed-language example

The FIRRTL circuit `top` declares `External` with `defname = bridge`.
The SystemVerilog module `bridge` in turn instantiates `implementation`,
a module defined in the same FIRRTL file.

```sh
cd "$GRHSIM_HOME"
examples=wolvrix/tests/ingest/data/firrtl/comb
grhsim --cc --top-module top --Mdir build/demo \
    "$examples/parallel_mixed.fir" "$examples/parallel_mixed.sv"
make -C build/demo -j4
```

The generated Makefile builds a static library in `build/demo`.

| File | Purpose |
| --- | --- |
| `grhsim_top.hpp` | Public class `GrhSIM_top` with ports `a` and `y` |
| `libgrhsim_top.a` | Compiled model to link with your C++ driver |
| `manifest.json` | Generated class, header, library and source names |

Create a driver that sets one input and reads the output after evaluation.

```sh
cat > build/demo.cpp <<'CPP'
#include "grhsim_top.hpp"
#include <cstdio>

int main() {
    GrhSIM_top dut;
    dut.init();
    dut.a = 1;
    dut.eval();
    std::printf("y = %u\n", static_cast<unsigned>(dut.y));
    return dut.y == 88 ? 0 : 1;
}
CPP

cat > build/demo.mk <<'MAKE'
build/run-demo: build/demo.cpp build/demo/grhsim_top.hpp build/demo/libgrhsim_top.a
	$(CXX) -std=c++20 -Ibuild/demo $< build/demo/libgrhsim_top.a -o $@
MAKE

make -f build/demo.mk CXX=clang++
./build/run-demo
```

The expected output is `y = 88`. The circuit adds 3, XORs the result with
85, then adds 7.

During generation, this example may report unconnected ports `a` and `y`
on a temporary instance of `bridge`. Check that the driver prints `y = 88`
and run `make test` to verify [all 256 input values](tests/mixed.cpp).

For a clocked design, call `init()` once before setting the inputs. Drive
the initial clock level and call `eval()` to settle the design. Call
`eval()` again after each clock transition. The driver controls reset and
clock timing.

## Generate a model for your design

Choose a dedicated output directory for each top. For example, if
`SimTop.fir` uses a module implemented in `SimJTAG.v`, run the following
from your design directory.

```sh
grhsim --top-module SimTop --Mdir build/model \
    -Ibuild/generated-src +define+DIFFTEST SimTop.fir SimJTAG.v
make -C build/model -j8
```

| Argument | Meaning |
| --- | --- |
| `--top-module TOP` | Required top-level module name |
| `--Mdir DIR` | Output directory, default `obj_dir` |
| `--cc` | Emit C++ and a Makefile, the default action |
| `.fir`, `.firrtl`, `.sv`, `.v` | Source files in the same invocation |
| `-I DIR`, `+incdir+DIR` | Search for includes, missing modules and FIRRTL resources |
| `-D NAME[=VALUE]`, `+define+NAME[=VALUE]` | Define a Verilog preprocessor macro |
| `-y DIR`, `-v FILE` | Search a Verilog library directory or load a library file |
| `-f FILE` | Resolve file list entries relative to the working directory |
| `-F FILE` | Resolve entries relative to the directory containing the list |

For larger designs, put the inputs and flags in a file such as `sources.f`.

```text
-Ibuild/generated-src
+define+DIFFTEST
SimTop.fir
SimJTAG.v
```

Run `grhsim --top-module SimTop --Mdir build/model -f sources.f` to generate
the same model. File lists support nesting, shell-style quoting and
environment variables. Rerun GRHSIM and then Make after changing the inputs.

Release models omit GRHSIM's internal execution counters, so
`perf_counters()` returns zeros. Performance counters in the design,
including XiangShan's `XSPerf`, continue to operate normally.

## Run XiangShan with DiffTest

The Kunminghu V2 integration is on XiangShan's `dev-kmhv2sting-grhsim`
branch. The tested XiangShan revision `adc5d2495` pins DiffTest
`99548cd48`. Use a shell with the XiangShan build dependencies, including
a JDK and Mill, and with `grhsim` and `clang++` on `PATH`.

```sh
cd "$GRHSIM_HOME/.."
git clone --branch dev-kmhv2sting-grhsim https://github.com/OpenXiangShan/XiangShan.git
cd XiangShan
export NOOP_HOME="$PWD"
make init
make emu GRHSIM=1 -j8
./build/emu -b 0 -e 0 -i ready-to-run/coremark-2-iteration.bin \
    --diff ready-to-run/riscv64-nemu-interpreter-so
```

Look for `Difftest enabled.` and `HIT GOOD TRAP`. The emulator uses the
CoreMark image and NEMU reference library from the `ready-to-run` submodule.

- `make grhsim -j8` is shorthand for `make emu GRHSIM=1 -j8`.
- `make test-grhsim -j8` builds the emulator and runs MicroBench against NEMU.
- `make emu-mk GRHSIM=1` stops after generating C++ in
  `build/grhsim-compile/model`. DiffTest normally builds the model and links
  the DPI-C implementations into `build/emu`.
- To reuse an existing model, set `GRHSIM_MODEL_DIR` to its absolute directory
  and use the matching DiffTest generated sources.

The current DiffTest adapter drives one top-level clock. It does not support
waveform capture, snapshots, structural coverage or multithreaded simulation.
The `-j8` option controls build parallelism.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| `grhsim: command not found` | Run `command -v grhsim` after adding the checkout's `bin` directory to `PATH`. |
| `missing virtual environment` | Run `./install.sh` from the checkout containing the launcher. |
| Installation runs out of memory | Lower the default of four build jobs with `CMAKE_BUILD_PARALLEL_LEVEL=2 ./install.sh`. |
| Unresolved FIRRTL external module | Supply the matching Verilog or SV source and check its module name against the FIRRTL `defname`. |
| Model compilation reports an unsupported `_BitInt` width | Select a Clang build with the required width and rebuild in a fresh output directory. |
