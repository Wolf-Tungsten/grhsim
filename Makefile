PYTHON ?= python3
VENV := build/venv
export CMAKE_BUILD_PARALLEL_LEVEL ?= 4

# Match the Wolvrix development toolchain while respecting user overrides.
ifeq ($(origin CC),default)
CC := clang
endif
ifeq ($(origin CXX),default)
CXX := clang++
endif
export CC CXX

.PHONY: py_install submodules
py_install: submodules
	"$(PYTHON)" -m venv "$(or $(realpath $(VENV)),$(VENV))"
	"$(VENV)/bin/python" -m pip install "pip>=23.1"
	"$(VENV)/bin/python" -m pip install --verbose --force-reinstall \
		--config-settings=build-dir="$(CURDIR)/build/wolvrix" \
		--config-settings='build.targets=wolvrix_python;wolvrix-libfst;svvm' ./wolvrix
	@test -x build/wolvrix/bin/svvm
	"$(VENV)/bin/python" -I -c 'import wolvrix; wolvrix.Session().close()'
	@bin/grhsim --fst-include
	@bin/grhsim --fst-library
	@bin/grhsim --cflags
	@bin/grhsim --ldflags
	@echo 'Activate with: source "$(abspath $(VENV))/bin/activate"'

submodules:
	git submodule update --init --recursive

EXAMPLE_DIR ?= build/example

.PHONY: example
example:
	$(GRHSIM_BIN) --cc --top-module Accumulator --Mdir "$(EXAMPLE_DIR)" \
		example/Accumulator.fir example/Adder.sv
	$(MAKE) -C "$(EXAMPLE_DIR)"
	$(CXX) -std=c++20 -I"$(EXAMPLE_DIR)" example/tb.cpp \
		"$(EXAMPLE_DIR)/libgrhsim_Accumulator.a" -o "$(EXAMPLE_DIR)/sim"
	"$(EXAMPLE_DIR)/sim"

GRHSIM_BIN ?= $(CURDIR)/bin/grhsim
GRHSIM_COVERAGE_BIN ?= $(CURDIR)/bin/grhsim-coverage
GRHSIM_EVOLUTION_BIN ?= $(CURDIR)/bin/grhsim-evolution

UVM_EXAMPLE_DIR ?= build/uvm_example
.PHONY: uvm_example
uvm_example:
	"$(GRHSIM_BIN)" --uvm --top uvm_example --dut uvm_example.dut \
		--Mdir "$(UVM_EXAMPLE_DIR)" example/Adder.sv example/uvm_example.sv --run

DPI_TEST_DIR ?= build/dpi
.PHONY: test-dpi-header
test-dpi-header:
	mkdir -p "$(DPI_TEST_DIR)"
	$(CC) -std=c11 $$($(GRHSIM_BIN) --cflags) tests/uvm/dpi_header.c -o "$(DPI_TEST_DIR)/dpi-c"
	$(CXX) -std=c++20 -x c++ $$($(GRHSIM_BIN) --cflags) tests/uvm/dpi_header.c -o "$(DPI_TEST_DIR)/dpi-cxx"
	"$(DPI_TEST_DIR)/dpi-c"
	"$(DPI_TEST_DIR)/dpi-cxx"

DEBUG_DIR ?= build/debug
.PHONY: example-debug
example-debug:
	$(GRHSIM_BIN) --top-module Accumulator --Mdir "$(DEBUG_DIR)" --trace-match 'adder.*' \
		--coverage --fsm value=0,3,6,9 example/Accumulator.fir example/Adder.sv
	$(MAKE) -C "$(DEBUG_DIR)" CPPFLAGS="$$($(GRHSIM_BIN) --cflags)"
	$(CXX) -std=c++20 -I"$(DEBUG_DIR)" example/debug.cpp "$(DEBUG_DIR)/libgrhsim_Accumulator.a" \
		$(shell $(GRHSIM_BIN) --ldflags) -o "$(DEBUG_DIR)/sim"
	cd "$(DEBUG_DIR)" && ./sim
	$(GRHSIM_COVERAGE_BIN) --missing --expect-arc value=0,3 --expect-arc value=3,6 \
		--expect-arc value=6,9 --json "$(DEBUG_DIR)/coverage.json" --lcov "$(DEBUG_DIR)/coverage.info" \
		--annotate "$(DEBUG_DIR)/annotated" --annotate-all --html "$(DEBUG_DIR)/html" "$(DEBUG_DIR)/coverage.dat"

.PHONY: test-topology
test-topology:
	"$(PYTHON)" tests/topology.py

.PHONY: test-incr
test-incr:
	"$(PYTHON)" -I tests/incremental.py "$(GRHSIM_BIN)"

.PHONY: test-incr-model
test-incr-model:
	test -n "$(INCR_MODEL)"
	$(MAKE) -C "$(INCR_MODEL)" CPPFLAGS="$$($(GRHSIM_BIN) --cflags)"
	$(CXX) -std=c++20 -I"$(INCR_MODEL)" $$($(GRHSIM_BIN) --cflags) tests/incremental.cpp \
		"$(INCR_MODEL)/libgrhsim_Top.a" $$($(GRHSIM_BIN) --ldflags) -o "$(INCR_MODEL)/sim"
	cd "$(INCR_MODEL)" && ./sim

TRACE_TEST_DIR ?= build/trace
TRACE_TEST_PCH ?= 1
.PHONY: test-trace test-trace-hierarchy
test-trace: test-trace-hierarchy
	$(MAKE) test-trace-hierarchy TRACE_HIER_DIR="$(TRACE_TEST_DIR)/state" TRACE_HIER_ARGS="--trace-level state-only"
	$(MAKE) test-trace-hierarchy TRACE_HIER_DIR="$(TRACE_TEST_DIR)/filtered" \
		TRACE_HIER_ARGS="--trace-match pipeline.stage.bus.payload.data --trace-match pipeline.stage.result__DOT__data --trace-match pipeline.stage.saved.data"
	$(GRHSIM_BIN) --cc --top-module Trace --Mdir "$(TRACE_TEST_DIR)" --trace-all tests/trace/Trace.sv
	$(MAKE) -C "$(TRACE_TEST_DIR)" CPPFLAGS="$$($(GRHSIM_BIN) --cflags)" GRHSIM_MODEL_PCH=$(TRACE_TEST_PCH)
	test "$(TRACE_TEST_PCH)" != 1 || test -s "$(TRACE_TEST_DIR)/grhsim_Trace_debug.hpp.pch"
	$(CXX) -std=c++20 -I"$(TRACE_TEST_DIR)" $$($(GRHSIM_BIN) --cflags) tests/trace/tb.cpp \
		"$(TRACE_TEST_DIR)/libgrhsim_Trace.a" $$($(GRHSIM_BIN) --ldflags) -o "$(TRACE_TEST_DIR)/sim"
	cd "$(TRACE_TEST_DIR)" && ./sim

TRACE_HIER_DIR ?= $(TRACE_TEST_DIR)/hierarchy
TRACE_HIER_ARGS ?= --trace-level default
test-trace-hierarchy:
	$(GRHSIM_BIN) --cc --top-module Hierarchy --Mdir "$(TRACE_HIER_DIR)" $(TRACE_HIER_ARGS) tests/trace/Hierarchy.fir
	$(MAKE) -C "$(TRACE_HIER_DIR)" CPPFLAGS="$$($(GRHSIM_BIN) --cflags)"
	$(CXX) -std=c++20 -I"$(TRACE_HIER_DIR)" $$($(GRHSIM_BIN) --cflags) $(if $(filter state-only,$(TRACE_HIER_ARGS)),-DSTATE_ONLY) \
		tests/trace/hierarchy.cpp "$(TRACE_HIER_DIR)/libgrhsim_Hierarchy.a" $$($(GRHSIM_BIN) --ldflags) -o "$(TRACE_HIER_DIR)/sim"
	cd "$(TRACE_HIER_DIR)" && ./sim

TOP_TEST_DIR ?= build/top-module
.PHONY: test-top-module
test-top-module:
	$(GRHSIM_BIN) --cc --top-module ParamTop --Mdir "$(TOP_TEST_DIR)/param" \
		--backdoor --coverage tests/top-module/ParamTop.sv
	$(GRHSIM_BIN) --cc --top-module SvTop --Mdir "$(TOP_TEST_DIR)/mixed" \
		tests/top-module/SvTop.sv tests/top-module/Child.fir
	$(MAKE) -C "$(TOP_TEST_DIR)/param"
	$(MAKE) -C "$(TOP_TEST_DIR)/mixed"
	$(CXX) -std=c++20 -I"$(TOP_TEST_DIR)/param" -I"$(TOP_TEST_DIR)/mixed" tests/top-module/tb.cpp \
		"$(TOP_TEST_DIR)/param/libgrhsim_ParamTop.a" "$(TOP_TEST_DIR)/mixed/libgrhsim_SvTop.a" \
		-o "$(TOP_TEST_DIR)/sim"
	"$(TOP_TEST_DIR)/sim"

INLINE_DIR ?= build/inline
.PHONY: test-inline
test-inline:
	$(GRHSIM_BIN) --cc --top-module Inline --Mdir "$(INLINE_DIR)" tests/inline/Inline.fir
	$(MAKE) -C "$(INLINE_DIR)"
	$(CXX) -std=c++20 -I"$(INLINE_DIR)" tests/inline/tb.cpp "$(INLINE_DIR)/libgrhsim_Inline.a" -o "$(INLINE_DIR)/sim"
	"$(INLINE_DIR)/sim"
	! $(GRHSIM_BIN) --cc -DBYPASS --top-module Inline --Mdir "$(INLINE_DIR)/conflict" tests/inline/Inline.fir > "$(INLINE_DIR)/conflict.log" 2>&1
	grep -F 'conflicting inline blackbox filename: Gate.sv' "$(INLINE_DIR)/conflict.log"
	! $(GRHSIM_BIN) --cc --top-module SideEffect --Mdir "$(INLINE_DIR)/side" tests/inline/SideEffect.sv > "$(INLINE_DIR)/side.log" 2>&1
	grep -F 'local blocking assignments' "$(INLINE_DIR)/side.log"

FULL_RESET_DIR ?= build/full-reset
.PHONY: test-full-reset
test-full-reset:
	$(GRHSIM_BIN) --cc --top-module FullReset --Mdir "$(FULL_RESET_DIR)" tests/full-reset/FullReset.fir tests/full-reset/ExtPass.sv
	$(MAKE) -C "$(FULL_RESET_DIR)"
	$(CXX) -std=c++20 -I"$(FULL_RESET_DIR)" tests/full-reset/tb.cpp "$(FULL_RESET_DIR)/libgrhsim_FullReset.a" -o "$(FULL_RESET_DIR)/sim"
	"$(FULL_RESET_DIR)/sim"
	! $(GRHSIM_BIN) --cc --top-module Conflict --Mdir "$(FULL_RESET_DIR)/conflict" tests/full-reset/Conflict.fir > "$(FULL_RESET_DIR)/conflict.log" 2>&1
	grep -F 'both synchronous and asynchronous full-reset domains' "$(FULL_RESET_DIR)/conflict.log"

PLUSARGS_DIR ?= build/plusargs
.PHONY: test-plusargs
test-plusargs:
	$(GRHSIM_BIN) --cc --top-module Args --Mdir "$(PLUSARGS_DIR)" $(PLUSARGS_FLAGS) tests/plusargs/Args.sv
	$(GRHSIM_BIN) --cc --top-module ArgsFir --Mdir "$(PLUSARGS_DIR)/fir" $(PLUSARGS_FLAGS) tests/plusargs/ArgsFir.fir
	$(MAKE) -C "$(PLUSARGS_DIR)"
	$(MAKE) -C "$(PLUSARGS_DIR)/fir"
	$(CXX) -std=c++20 -I"$(PLUSARGS_DIR)" -I"$(PLUSARGS_DIR)/fir" tests/plusargs/tb.cpp \
		"$(PLUSARGS_DIR)/libgrhsim_Args.a" "$(PLUSARGS_DIR)/fir/libgrhsim_ArgsFir.a" -o "$(PLUSARGS_DIR)/sim"
	"$(PLUSARGS_DIR)/sim" ignored +verbose_extra +limit=43 +limit=98 +mask=fF3a +step=-7 \
		+binary=10_01 +octal=175 +word=abc +wide=11000000000000000 +rate=1.25 +path=dir/data

HIER_FORMAT_DIR ?= build/hier-format
.PHONY: test-hier-format
test-hier-format:
	$(GRHSIM_BIN) --cc --top-module HierFormat --Mdir "$(HIER_FORMAT_DIR)" tests/hier-format/HierFormat.sv
	$(MAKE) -C "$(HIER_FORMAT_DIR)"
	$(CXX) -std=c++20 -I"$(HIER_FORMAT_DIR)" tests/hier-format/tb.cpp \
		"$(HIER_FORMAT_DIR)/libgrhsim_HierFormat.a" -o "$(HIER_FORMAT_DIR)/sim"
	"$(HIER_FORMAT_DIR)/sim"

ASSERT_TEST_DIR ?= build/assertions
.PHONY: test-assertions
test-assertions:
	@mkdir -p "$(ASSERT_TEST_DIR)"
	$(GRHSIM_BIN) --cc --top-module Check --Mdir "$(ASSERT_TEST_DIR)" $(ASSERT_TEST_FLAGS) \
		tests/assertions/Check.sv 2>"$(ASSERT_TEST_DIR)/generate.log" || \
		{ cat "$(ASSERT_TEST_DIR)/generate.log"; exit 1; }
	$(MAKE) -C "$(ASSERT_TEST_DIR)"
	$(CXX) -std=c++20 -I"$(ASSERT_TEST_DIR)" tests/assertions/tb.cpp \
		"$(ASSERT_TEST_DIR)/libgrhsim_Check.a" -o "$(ASSERT_TEST_DIR)/sim"
	cd "$(ASSERT_TEST_DIR)" && "$(PYTHON)" -I "$(CURDIR)/tests/assertions/check.py"

# Opt-in: the model holds 2 GiB, with extra buffers for backdoor and snapshot tests.
LARGE_MEM_DIR ?= build/large-memory
.PHONY: test-large-memory
test-large-memory:
	$(GRHSIM_BIN) --cc --top-module Ram --Mdir "$(LARGE_MEM_DIR)" $(LARGE_MEM_FLAGS) \
		$(if $(filter 1,$(LARGE_MEM_ACCESS)),--backdoor --snapshot) tests/large-memory/Ram.fir
	$(MAKE) -C "$(LARGE_MEM_DIR)"
	$(CXX) -std=c++20 -O2 -pthread $(if $(filter 1,$(LARGE_MEM_ACCESS)),-DTEST_ACCESS) -I"$(LARGE_MEM_DIR)" \
		tests/large-memory/tb.cpp "$(LARGE_MEM_DIR)/libgrhsim_Ram.a" -o "$(LARGE_MEM_DIR)/sim"
	"$(LARGE_MEM_DIR)/sim"

COVERAGE_TEST_DIR ?= build/coverage-tests
.PHONY: test-coverage-conditions
test-coverage-conditions:
	$(GRHSIM_BIN) --top-module Conditions --Mdir "$(COVERAGE_TEST_DIR)/sv" \
		--coverage-line --coverage-condition tests/coverage/Conditions.sv
	$(MAKE) -C "$(COVERAGE_TEST_DIR)/sv"
	$(CXX) -std=c++20 -I"$(COVERAGE_TEST_DIR)/sv" tests/coverage/conditions.cpp \
		"$(COVERAGE_TEST_DIR)/sv/libgrhsim_Conditions.a" -o "$(COVERAGE_TEST_DIR)/conditions"
	cd "$(COVERAGE_TEST_DIR)" && ./conditions
	$(GRHSIM_COVERAGE_BIN) --json "$(COVERAGE_TEST_DIR)/conditions.json" "$(COVERAGE_TEST_DIR)/conditions.dat"

.PHONY: test-coverage-model
test-coverage-model: test-coverage-conditions
	$(GRHSIM_BIN) --top-module CoverageProbe --Mdir "$(COVERAGE_TEST_DIR)/model" \
		--coverage-toggle --coverage-condition tests/coverage/Probe.fir
	$(MAKE) -C "$(COVERAGE_TEST_DIR)/model"
	$(CXX) -std=c++20 -I"$(COVERAGE_TEST_DIR)/model" tests/coverage/probe.cpp \
		"$(COVERAGE_TEST_DIR)/model/libgrhsim_CoverageProbe.a" -o "$(COVERAGE_TEST_DIR)/probe"
	cd "$(COVERAGE_TEST_DIR)" && ./probe
	$(GRHSIM_COVERAGE_BIN) --json "$(COVERAGE_TEST_DIR)/coverage.json" "$(COVERAGE_TEST_DIR)/coverage.dat"

.PHONY: test-coverage
test-coverage:
	@mkdir -p "$(COVERAGE_TEST_DIR)"
	TMPDIR="$(abspath $(COVERAGE_TEST_DIR))" "$(PYTHON)" -I tests/coverage_report.py

# Experimental edge-driven SV testbench. Requires the separate wolvrix-svvm build.
SVVM_BUILD ?= $(CURDIR)/wolvrix/build
.PHONY: test-svvm-accumulator
test-svvm-accumulator: example
	$(CXX) -std=c++20 -I"$(EXAMPLE_DIR)" -Iwolvrix/include tests/uvm/accumulator.cpp \
		"$(EXAMPLE_DIR)/libgrhsim_Accumulator.a" -L"$(SVVM_BUILD)" -lwolvrix-svvm \
		-Wl,-rpath,"$(abspath $(SVVM_BUILD))" -o "$(EXAMPLE_DIR)/svvm-sim"
	"$(EXAMPLE_DIR)/sim" >"$(EXAMPLE_DIR)/reference.txt"
	"$(EXAMPLE_DIR)/svvm-sim" tests/uvm/accumulator.sv >"$(EXAMPLE_DIR)/interpreted.txt"
	diff -u "$(EXAMPLE_DIR)/reference.txt" "$(EXAMPLE_DIR)/interpreted.txt"
	"$(EXAMPLE_DIR)/svvm-sim" tests/uvm/object_driver.sv "$(UVM_CORE)/src/uvm_pkg.sv" >"$(EXAMPLE_DIR)/object.txt"
	diff -u "$(EXAMPLE_DIR)/reference.txt" "$(EXAMPLE_DIR)/object.txt"
	sed 's/check(3, 10)/check(3, 11)/' tests/uvm/accumulator.sv >"$(EXAMPLE_DIR)/bad.sv"
	@if "$(EXAMPLE_DIR)/svvm-sim" "$(EXAMPLE_DIR)/bad.sv" >"$(EXAMPLE_DIR)/negative.log" 2>&1; then \
		echo "Missed scoreboard error" >&2; exit 1; \
	fi
	grep -F 'SV monitor mismatch at cycle 3' "$(EXAMPLE_DIR)/negative.log"

.PHONY: test-svvm-package
test-svvm-package:
	@mkdir -p "$(EXAMPLE_DIR)"
	$(CXX) -std=c++20 -Iwolvrix/include tests/uvm/package.cpp \
		-L"$(SVVM_BUILD)" -lwolvrix-svvm -Wl,-rpath,"$(abspath $(SVVM_BUILD))" -o "$(EXAMPLE_DIR)/package"
	"$(EXAMPLE_DIR)/package" "$(UVM_CORE)/src/uvm_pkg.sv"

.PHONY: svvm-model
svvm-model:
	$(GRHSIM_BIN) --cc --top-module Accumulator --Mdir "$(EXAMPLE_DIR)" \
		example/Accumulator.fir example/Adder.sv
	$(MAKE) -C "$(EXAMPLE_DIR)" CPPFLAGS=-fPIC
	$(CXX) -std=c++20 -fPIC -shared -I"$(EXAMPLE_DIR)" -Iwolvrix/include tests/uvm/model.cpp \
		"$(EXAMPLE_DIR)/libgrhsim_Accumulator.a" -o "$(EXAMPLE_DIR)/accumulator.so"

# The CLI invokes these after elaborating an explicit SVVM partition.
.PHONY: svvm-partition-model svvm-partition-dpi
svvm-partition-model:
	$(MAKE) -C "$(MODEL_DIR)" CPPFLAGS='-fPIC $(if $(MODEL_FST_INCLUDE),-I"$(MODEL_FST_INCLUDE)")'
	$(CXX) -std=c++20 -fPIC -shared -Iwolvrix/include -I"$(MODEL_DIR)" \
		"$(MODEL_DIR)/adapter.cpp" "$(MODEL_DIR)/libgrhsim_$(MODEL_TOP).a" \
		$(if $(MODEL_FST_LIBRARY),"$(MODEL_FST_LIBRARY)" -lz) -o "$(MODEL_DIR)/model.so"

svvm-partition-dpi:
	$(CXX) -std=c++20 -fPIC -shared -Iinclude -I"$(UVM_CORE)/src/dpi" \
		tests/uvm/regex.cpp -o "$(MODEL_DIR)/regex.so"

NIX ?= nix
NIX_TEST_DIR ?= $(CURDIR)/build/nix
NIX_FLAGS ?= --extra-experimental-features 'nix-command flakes'

.PHONY: update-nix check-nix nix-build nix-shell nix-check
update-nix:
	"$(PYTHON)" scripts/update_nix.py

check-nix:
	"$(PYTHON)" scripts/update_nix.py --check

nix-build:
	$(NIX) $(NIX_FLAGS) build .#grhsim --print-build-logs

nix-shell:
	$(NIX) $(NIX_FLAGS) develop

nix-check: check-nix
	$(NIX) $(NIX_FLAGS) flake check --print-build-logs
	$(NIX) $(NIX_FLAGS) develop --command $(MAKE) example example-debug \
		EXAMPLE_DIR="$(NIX_TEST_DIR)/example" DEBUG_DIR="$(NIX_TEST_DIR)/debug"

MAP_DIR ?= $(CURDIR)/build/map
MAP_ENCODINGS := test-map-packed test-map-split test-map-default test-map-observable
MAP_TESTS := test-map-two test-map-wildcards test-map-index test-map-four test-map-storage test-map-control test-map-host test-map-mem test-map-array test-map-shape test-map-known test-map-guarded \
	test-map-power test-map-power-guarded test-map-power-mem test-map-power-mem-guarded test-map-residual test-map-sync test-map-tree test-map-decoder \
	test-map-pairs test-map-pairs-backdoor $(MAP_ENCODINGS) test-map-feedback test-map-plusargs test-map-plusargs-guarded
.PHONY: test-map $(MAP_TESTS) test-map-invalid test-map-encoding
test-map: $(MAP_TESTS) test-map-invalid test-map-encoding
test-map-two test-map-four: MAP_TOP := MapProbe
test-map-wildcards: MAP_TOP := Wildcards
test-map-index: MAP_TOP := Index
test-map-storage: MAP_TOP := Storage
test-map-control: MAP_TOP := Control
test-map-host: MAP_TOP := Host
test-map-mem: MAP_TOP := Mem
test-map-array: MAP_TOP := Array
test-map-shape: MAP_TOP := Shape
test-map-known: MAP_TOP := Known
test-map-tree: MAP_TOP := Tree
test-map-decoder: MAP_TOP := Decoder
test-map-decoder: MAP_EXT := fir
test-map-guarded: MAP_TOP := Guarded
test-map-guarded: MAP_FLAGS := --guarded-four-state
test-map-plusargs test-map-plusargs-guarded: MAP_TOP := ArgBits
test-map-plusargs test-map-plusargs-guarded: MAP_BENCH := plusargs
test-map-plusargs-guarded: MAP_FLAGS := --guarded-four-state
test-map-power test-map-power-guarded: MAP_TOP := Power
test-map-power test-map-power-guarded: MAP_BENCH := power
test-map-power: MAP_FLAGS := --randomize-uninitialized
test-map-power-guarded: MAP_FLAGS := --randomize-uninitialized --guarded-four-state
test-map-power-mem test-map-power-mem-guarded: MAP_TOP := Mem
test-map-power-mem-guarded: MAP_BENCH := power-mem
test-map-residual: MAP_TOP := Mem
test-map-residual: MAP_EXT := fir
test-map-residual: MAP_FLAGS := --firrtl-init random --firrtl-invalid firtool-sv --randomize-initial-x --snapshot
test-map-pairs test-map-pairs-backdoor: MAP_TOP := Pairs
test-map-pairs test-map-pairs-backdoor: MAP_BENCH := pairs
test-map-pairs test-map-pairs-backdoor: MAP_FLAGS := --randomize-initial-x
test-map-pairs-backdoor: MAP_FLAGS += --backdoor
$(MAP_ENCODINGS): MAP_TOP := Packed
$(MAP_ENCODINGS): MAP_BENCH := packed
$(MAP_ENCODINGS): MAP_FLAGS := --randomize-initial-x
test-map-pairs test-map-pairs-backdoor test-map-split: MAP_FLAGS += --no-packed-logic
test-map-packed test-map-observable test-map-feedback: MAP_FLAGS += --packed-logic
test-map-feedback test-map-pairs test-map-pairs-backdoor: MAP_STATS = --simplify-stats "$(MAP_DIR)/$@/stats.json"
test-map-observable: MAP_FLAGS += --snapshot
test-map-feedback: MAP_TOP := Feedback
test-map-feedback: MAP_EXT := fir
test-map-sync: MAP_TOP := Sync
test-map-power-mem test-map-power-mem-guarded test-map-sync: MAP_FLAGS := --firrtl-init random --firrtl-invalid firtool-sv
test-map-power-mem-guarded: MAP_FLAGS += --guarded-four-state
test-map-array test-map-mem test-map-shape test-map-power-mem test-map-power-mem-guarded test-map-sync: MAP_EXT := fir
test-map-two: MAP_BENCH := bench
$(MAP_TESTS): MAP_BENCH ?= $(patsubst test-map-%,%,$@)
$(MAP_TESTS):
	$(GRHSIM_BIN) --top-module $(MAP_TOP) $(MAP_FLAGS) $(MAP_STATS) $(if $(filter-out test-map-two test-map-wildcards,$@),--logic-domain 4state) \
		--Mdir "$(MAP_DIR)/$@" tests/map/$(MAP_TOP).$(or $(MAP_EXT),sv)
	$(MAKE) -C "$(MAP_DIR)/$@"
	$(CXX) -O3 -std=c++20 -I"$(MAP_DIR)/$@" tests/map/$(MAP_BENCH).cpp \
		"$(MAP_DIR)/$@/libgrhsim_$(MAP_TOP).a" -o "$(MAP_DIR)/$@/sim"
	"$(MAP_DIR)/$@/sim" $(if $(filter $(MAP_ENCODINGS),$@),"$(MAP_DIR)/$@/values")
	$(if $(filter test-map-pairs%,$@),grep -F '"unread-pairs": $(if $(filter test-map-pairs,$@),1,0)' "$(MAP_DIR)/$@/stats.json")
	$(if $(filter test-map-feedback,$@),grep -F '"fixed_point_count": 0' "$(MAP_DIR)/$@/stats.json")

test-map-encoding: $(MAP_ENCODINGS)
	grep -q 'grhsim_packed::randomize' "$(MAP_DIR)/test-map-packed/"*_tu*.cpp
	grep -q 'grhsim_packed::randomize' "$(MAP_DIR)/test-map-default/"*_tu*.cpp
	! grep -q 'grhsim_packed::randomize' "$(MAP_DIR)/test-map-split/"*_tu*.cpp
	! grep -q 'grhsim_packed::randomize' "$(MAP_DIR)/test-map-observable/"*_tu*.cpp
	cmp "$(MAP_DIR)/test-map-packed/values" "$(MAP_DIR)/test-map-split/values"
	cmp "$(MAP_DIR)/test-map-default/values" "$(MAP_DIR)/test-map-split/values"
	cmp "$(MAP_DIR)/test-map-observable/values" "$(MAP_DIR)/test-map-split/values"

test-map-invalid:
	@mkdir -p "$(MAP_DIR)"
	@if $(GRHSIM_BIN) --top-module Collision --logic-domain 4state --Mdir "$(MAP_DIR)/$@" \
		tests/map/Collision.sv >"$(MAP_DIR)/$@.log" 2>&1; then exit 1; fi
	grep -F 'port name collision: a__bval' "$(MAP_DIR)/$@.log"
	@if $(GRHSIM_BIN) --top-module Power --randomize-uninitialized --Mdir "$(MAP_DIR)/$@" \
		tests/map/Power.sv >"$(MAP_DIR)/$@-random.log" 2>&1; then exit 1; fi
	grep -F -- '--randomize-uninitialized requires --logic-domain 4state' "$(MAP_DIR)/$@-random.log"
	@set -e; for args in "" "--logic-domain 4state --guarded-four-state" "--logic-domain 4state --randomize-uninitialized"; do \
		if $(GRHSIM_BIN) --top-module Power --randomize-initial-x $$args --Mdir "$(MAP_DIR)/$@" \
			tests/map/Power.sv >"$(MAP_DIR)/$@-residual.log" 2>&1; then exit 1; fi; \
		grep -F -- '--randomize-initial-x' "$(MAP_DIR)/$@-residual.log" | grep 'error:'; \
	done

.PHONY: bench-map
bench-map: test-map-two test-map-four
	$(CXX) -O3 -std=c++20 -I"$(MAP_DIR)/test-map-four" tests/map/bench.cpp \
		"$(MAP_DIR)/test-map-four/libgrhsim_MapProbe.a" -o "$(MAP_DIR)/test-map-four/bench"
	@set -e; for run in 1 2 3 4 5 6 7; do \
		for exe in $(if $(MAP_BASELINE),"$(MAP_BASELINE)/sim") "$(MAP_DIR)/test-map-two/sim" "$(MAP_DIR)/test-map-four/bench"; do \
			printf '%s ' "$$exe"; "$$exe"; \
		done; \
	done

EVOLUTION_TEST_DIR ?= build/test-evolution
.PHONY: test-evolution
test-evolution:
	"$(GRHSIM_BIN)" --cc --threads 4x2 --collect-evolution-db --top-module Accumulator \
		--Mdir "$(EVOLUTION_TEST_DIR)" example/Accumulator.fir example/Adder.sv
	$(MAKE) -C "$(EVOLUTION_TEST_DIR)"
	$(CXX) -std=c++20 -I"$(EVOLUTION_TEST_DIR)" tests/evolution.cpp \
		"$(EVOLUTION_TEST_DIR)/libgrhsim_Accumulator.a" -o "$(EVOLUTION_TEST_DIR)/emu"
	"$(PYTHON)" -I tests/evolution.py "$(GRHSIM_BIN)" "$(GRHSIM_EVOLUTION_BIN)" "$(EVOLUTION_TEST_DIR)/emu"
