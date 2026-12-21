#!/usr/bin/env bash
set -euo pipefail

[[ $(clang++ -dumpversion) == 22.1.8 ]]
test -s /usr/include/zlib.h
test ! -d /usr/include/c++/12
python3 -m pip install --no-index "$1"
python3 -m pip check
grhsim --version
test "$(grhsim --cflags)" = "-I$(grhsim --fst-include)"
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
for guide in README.md docs/{model,coverage,waveform,xiangshan}.md; do
    test -s "$root/$guide"
done
cp -R "$root/example" .

make example example-debug GRHSIM_BIN=grhsim GRHSIM_COVERAGE_BIN=grhsim-coverage
test -s build/debug/accumulator.fst
test -s build/debug/html/index.html
test -s build/debug/coverage.info
test "$(build/example/sim | cut -d= -f4 | xargs)" = "0 3 10 4"
