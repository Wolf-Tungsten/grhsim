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
grhsim --cc --top-module Wiring --Mdir build/wiring Wiring.fir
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
root="$(dirname "$skill")/../.."
for guide in README.md docs/{model,backdoor,coverage,waveform,xiangshan}.md; do
    test -s "$root/$guide"
done
cp -R "$root/example" .

make test-dpi-header example example-debug GRHSIM_BIN=grhsim GRHSIM_COVERAGE_BIN=grhsim-coverage
test -s build/debug/accumulator.fst
test -s build/debug/html/index.html
test -s build/debug/coverage.info
test "$(build/example/sim | cut -d= -f4 | xargs)" = "0 3 10 4"

make example GRHSIM_BIN='grhsim --threads 4 --backdoor' EXAMPLE_DIR=build/parallel
test "$(build/parallel/sim | cut -d= -f4 | xargs)" = "0 3 10 4"
python3 -c 'import json; assert json.load(open("build/parallel/manifest.json"))["sim_threads"] == 4'
grep -F 'Accumulator.value' build/parallel/backdoor-index.tsv
