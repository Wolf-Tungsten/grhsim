# Run a UVM testbench

Use `grhsim --uvm` for experimental UVM support. GRHSIM compiles the selected
RTL instances and invokes SVVM to run the SystemVerilog testbench. Both the
wheel and the default source build include SVVM. No separate simulator or
build option is required.

## Prepare the tools

Follow the [installation guide](../README.md#1-install) and put `grhsim`
on PATH. Keep Clang and GNU Make available to build the DUT and DPI bridge.
Supply your own Accellera UVM source tree (tested with 2020.3.1). GRHSIM
does not download UVM Core or require it for ordinary RTL simulation.

```sh
export UVM_CORE=/path/to/uvm-core
test -f "$UVM_CORE/src/uvm_pkg.sv"
grhsim --uvm --help
```

The wheel targets x86-64 Linux with glibc. The native DPI bridge supports
the x86-64 System V and AArch64 ELF calling conventions.

## Run the bundled example

With the wheel, start in a writable directory:

```sh
examples="$(dirname "$(grhsim --skill-path)")/../../example"
grhsim --uvm --top uvm_example --dut uvm_example.dut \
  --Mdir build/uvm_example "$examples/Adder.sv" "$examples/uvm_example.sv" --run
```

From the source checkout, the equivalent command is:

```sh
make uvm_example
```

`UVM_CORE` contains `src/uvm_pkg.sv`. The [testbench](../example/uvm_example.sv)
instantiates [Adder](../example/Adder.sv) as `uvm_example.dut` and runs
`adder_test`. Expect `2 + 3 = 5` and `250 + 10 = 4` (8-bit wraparound), with
zero UVM errors and fatals. A mismatch raises a fatal report. The launcher is
`build/uvm_example/simv`; set `UVM_EXAMPLE_DIR` to change the output directory.

## Use your own files

Replace the example top, DUT instance path and input files:

```sh
grhsim --uvm --top tb_top --dut tb_top.dut -F inputs.f --Mdir build/my_test
build/my_test/simv --seed 17 +UVM_TESTNAME=my_test
```

To build and run in one step, append `--run -- +UVM_TESTNAME=my_test` to
the `grhsim` command instead of invoking `simv` separately. Keep the installed
runtime, build directory, input sources and UVM Core tree in place for reruns.

Use the elaborated instance path, not the RTL module name. Repeat `--dut`
for multiple independent instances. Paths inside `-F` lists are relative to
the list; `-f` resolves them from the working directory. Use `--uvm-core`
instead of exporting `UVM_CORE`, or list `src/uvm_pkg.sv` before its importers
to select the library directly. DPI is enabled by default;
use `-DUVM_NO_DPI` to disable it. The RTL boundary is two-state; unknown
inputs are rejected unless you explicitly select `--x-input-zero`.
See [partition limits](../wolvrix/docs/svvm-partition.md#current-limits).

## Access DUT signals from SystemVerilog

Reference packed DUT ports, internal wires and registers by their elaborated
paths. The partitioner discovers these cross-module references (XMR) in the
testbench. No extra flag is needed. For a retained register, a procedural
assignment deposits a value and the next RTL write can replace it.

```systemverilog
initial begin
    @(posedge dut.u.ready);
    $display("state = %h", $root.tb_top.dut.u.state);
    dut.u.state[7:4] = 4'hb;
end
```

Read combinational results after the DUT has settled. Clocked assertions
sample the value before the edge. The register interface becomes available
after the first evaluation. It rejects X/Z deposits and writes to
combinational probes. Unpacked memories, continuous drives into the DUT,
`force` and `release` are outside this interface. The separate string-based
`uvm_hdl_read` and `uvm_hdl_deposit` calls still require an explicit
`--backdoor-path tb_top.dut.u.state` for each register up to 64 bits.

## Waveforms and coverage

Enable either option independently or combine them. No C++ testbench is needed:

```sh
grhsim --uvm --top tb_top --dut tb_top.dut -F inputs.f --Mdir build/my_test \
  --trace-fst --coverage
build/my_test/simv +UVM_TESTNAME=my_test
grhsim-coverage --json build/my_test/coverage.json build/my_test/coverage.dat
```

The default output directory is `--Mdir`. To keep runs separate, use
`build/my_test/simv --debug-dir results/seed17 --seed 17 +UVM_TESTNAME=my_test`.
Relative debug directories resolve from the directory where you invoke `simv`.
Running again in the same directory replaces the files.

- `--trace-fst` writes `wave.fst` with DUT ports and retained state. Use
  `--trace-all` for named internal nets as well. The scheduler records settled
  values at simulation timestamps, not individual model evaluations.
- `--coverage` writes RTL line, branch, condition, toggle and FSM counts to
  `coverage.dat`. Combine `--coverage-line`, `--coverage-branch`,
  `--coverage-condition`, `--coverage-toggle` and `--coverage-fsm` for a subset.
  See [counting rules](coverage.md#interpret-the-counts).
  With multiple DUTs, each FST and RTL coverage filename starts with the
  instance path, e.g. `tb_top.dut.wave.fst` and `tb_top.dut.coverage.dat`.
  For an explicit FSM in an ordinary module wrapper, use the model-local
  path, e.g. `--fsm dut.phase=0,1,2` for the register `tb_top.dut.phase`.
- Coverage also writes one `functional-coverage.json` per run. Each entry
  identifies a covergroup, its instance number, a coverpoint or cross, the
  sample count and the ordered bin hit counts. Explicit scalar bins also
  include `bin_names`. Without coverage options, the usual functional
  coverage summary still appears in the log.

For benches using `$dumpfile("wave.vcd"); $dumpvars(0, dut);`, SVVM writes
a separate text VCD of selected DUT **ports** even without `--trace-fst`.
Relative `$dumpfile` paths use the original build working directory, not
`--Mdir` or `--debug-dir`. Keep the VCD and FST paths distinct.
Use a DUT or parent module scope, or omit the
arguments to select all DUTs. Individual variables and UVM class objects
are not supported. Use FST for internal RTL signals.

## Build a DPI library

For a C or C++ DPI library, include `<svdpi.h>` and compile with the flags from
`grhsim --cflags`. Both source and wheel installations supply the header.
It defines `svBit`, `svLogic`, packed vector words, X/Z constants and bit-select
helpers. This is not a full VPI or open-array API. The UVM regex bridge builds
against the Accellera sources without external simulator headers.
