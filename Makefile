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

COVERAGE_TEST_DIR ?= build/coverage-tests
.PHONY: test-coverage
test-coverage:
	@mkdir -p "$(COVERAGE_TEST_DIR)"
	TMPDIR="$(abspath $(COVERAGE_TEST_DIR))" "$(PYTHON)" -I tests/coverage_report.py
