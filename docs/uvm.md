# Run a UVM testbench

Experimental UVM support requires the source build, not the wheel. SVVM runs
the SystemVerilog testbench and GRHSIM compiles the selected RTL instances.
No external simulator is required.

## Prepare the tools

Start with the [source prerequisites](../README.md#12-build-from-source)
on Linux with glibc. SVVM uses system context switching and a native DPI
bridge for the x86-64 System V and AArch64 ELF ABIs. From the GRHSIM root:

```sh
make py_install
```

The default source build includes `build/wolvrix/bin/svvm`. It neither
downloads nor requires UVM Core. For UVM testbenches, provide your own
Accellera UVM source tree (tested with 2020.3.1).

## Run the bundled example

From the GRHSIM source root after setup:

```sh
export UVM_CORE=/path/to/uvm-core
make uvm_example
```

Alternatively, pass the path to Make directly and optionally override SVVM:

```sh
make uvm_example SVVM_BIN=/path/to/bin/svvm UVM_CORE=/path/to/uvm-core
```

`UVM_CORE` contains `src/uvm_pkg.sv`. The [testbench](../example/uvm_example.sv)
instantiates [Adder](../example/Adder.sv) as `uvm_example.dut` and runs
`adder_test`. Expect `2 + 3 = 5` and `250 + 10 = 4` (8-bit wraparound), with
zero UVM errors and fatals. A mismatch raises a fatal report. The launcher is
`build/uvm_example/simv`; set `UVM_EXAMPLE_DIR` to change the output directory.

## Use your own files

Replace the example top, DUT instance path and input files:

```sh
bin/grhsim --uvm --top tb_top --dut tb_top.dut -F inputs.f --Mdir build/my_test
build/my_test/simv --seed 17 +UVM_TESTNAME=my_test
```

To build and run in one step, append `--run -- +UVM_TESTNAME=my_test` to
the `bin/grhsim` command instead of invoking `simv` separately.

Use the elaborated instance path, not the RTL module name. Repeat `--dut`
for multiple independent instances. Paths inside `-F` lists are relative to
the list; `-f` resolves them from the working directory. Use `--uvm-core`
instead of exporting `UVM_CORE`, or list `src/uvm_pkg.sv` before its importers
to select the library directly. DPI is enabled by default;
use `-DUVM_NO_DPI` to disable it. The RTL boundary is two-state; unknown
inputs are rejected unless you explicitly select `--x-input-zero`.
See [partition limits](../wolvrix/docs/svvm-partition.md#current-limits).

## Build a DPI library

For a C or C++ DPI library, include `<svdpi.h>` and compile with the flags from
`grhsim --cflags`. Both source and wheel installations supply the header.
It defines `svBit`, `svLogic`, packed vector words, X/Z constants and bit-select
helpers. This is not a full VPI or open-array API. The UVM regex bridge builds
against the Accellera sources without external simulator headers.
