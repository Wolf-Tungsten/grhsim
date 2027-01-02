#!/usr/bin/env bash
set -euo pipefail

[[ $(clang++ -dumpversion) == 22.1.8 ]]
test -s /usr/include/zlib.h
test ! -d /usr/include/c++/12
python3 -m pip install --no-index "$1"
python3 -m pip check
test "grhsim $(basename "$1" | cut -d- -f2)" = "$(grhsim --version)"
cat > Wiring.fir <<'FIRRTL'
FIRRTL version 6.0.0
circuit Wiring :%[[
  {"class":"firrtl.passes.wiring.SourceAnnotation","target":"~|Wiring>x","pin":"signal"},
  {"class":"firrtl.passes.wiring.SinkAnnotation","target":"~|Child>data","pin":"signal"}
]]
  module Child :
    output y : UInt<8>
    wire data : UInt<8>
    invalidate data
    connect y, data
  public module Wiring :
    input x : UInt<8>
    output y : UInt<8>
    inst c of Child
    connect y, c.y
FIRRTL
grhsim --cc --incr --top-module Wiring --Mdir build/wiring Wiring.fir
grhsim --cc --incr --top-module Wiring --Mdir build/wiring Wiring.fir | grep -F 'incremental hit'
test -s build/wiring/grhsim_Wiring.hpp
test "$(grhsim --cflags)" = "-I$(grhsim --fst-include)"
test -s "$(grhsim --fst-include)/svdpi.h"
fst=$(grhsim --fst-library)
test "$(grhsim --ldflags)" = "$fst -lz"
if grhsim --ldflags --cflags 2>/dev/null; then
    echo "Expected combined queries to fail" >&2
    exit 1
fi
skill=$(grhsim --skill-path)
test -s "$skill"
grep -Fx 'name: grhsim' "$skill"
grhsim --help | grep -F "$skill"
grhsim-evolution --help | grep -F evolution.db
root="$(dirname "$skill")/../.."
for guide in README.md docs/{evolution,model,backdoor,coverage,waveform,xiangshan,uvm,four-state}.md wolvrix/docs/svvm-partition.md; do
    test -s "$root/$guide"
done
cp -R "$root/example" .

grhsim --uvm --help | grep -F -- '--dut'
test -x "$root/bin/svvm"
test -s "$root/wolvrix/include/svvm/model.hpp"
test -s "$root/tests/uvm/regex.cpp"
grhsim --logic-domain 4state --top-module Adder --Mdir build/four example/Adder.sv
grep -F 'sum__bval' build/four/grhsim_Adder.hpp
if [[ -n ${UVM_CORE:-} ]]; then
    grhsim --uvm --top uvm_example --dut uvm_example.dut --Mdir build/uvm_example --trace-fst --coverage \
        "$root/example/Adder.sv" "$root/example/uvm_example.sv" --run 2>&1 | tee uvm.log
    grep -F '2 + 3 = 5' uvm.log
    grep -F '250 + 10 = 4' uvm.log
    grep -E '^UVM_ERROR *: *0$' uvm.log
    grep -E '^UVM_FATAL *: *0$' uvm.log
    test -s build/uvm_example/wave.fst
    test -s build/uvm_example/functional-coverage.json
    grhsim-coverage --include-continuous --json build/uvm_example/coverage.json build/uvm_example/coverage.dat
    python3 -c 'import json; assert json.load(open("build/uvm_example/coverage.json"))["summary"]["lines"]["covered"] == 1'
else
    if grhsim --uvm --top uvm_example --dut uvm_example.dut example/*.sv 2>uvm.log; then
        echo "Expected missing UVM Core to fail" >&2
        exit 1
    fi
    grep -F 'set UVM_CORE' uvm.log
fi

make test-inline test-plusargs test-full-reset test-hier-format GRHSIM_BIN=grhsim
make test-dpi-header example example-debug GRHSIM_BIN=grhsim GRHSIM_COVERAGE_BIN=grhsim-coverage
test -s build/debug/accumulator.fst
test -s build/debug/html/index.html
test -s build/debug/coverage.info
test "$(build/example/sim | cut -d= -f4 | xargs)" = "0 3 10 4"

make example GRHSIM_BIN='grhsim --threads 4 --backdoor' EXAMPLE_DIR=build/parallel
test "$(build/parallel/sim | cut -d= -f4 | xargs)" = "0 3 10 4"
python3 -c 'import json; assert json.load(open("build/parallel/manifest.json"))["sim_threads"] == 4'
grep -F 'Accumulator.value' build/parallel/backdoor-index.tsv
