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
		--config-settings='build.targets=wolvrix_python;wolvrix-libfst' ./wolvrix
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
.PHONY: test-coverage
test-coverage:
	@mkdir -p "$(COVERAGE_TEST_DIR)"
	TMPDIR="$(abspath $(COVERAGE_TEST_DIR))" "$(PYTHON)" -I tests/coverage_report.py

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
