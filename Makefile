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
	@echo 'Activate with: source "$(abspath $(VENV))/bin/activate"'

submodules:
	git submodule update --init --recursive

EXAMPLE_DIR ?= build/example

.PHONY: example
example:
	bin/grhsim --cc --top-module Accumulator --Mdir "$(EXAMPLE_DIR)" \
		example/Accumulator.fir example/Adder.sv
	$(MAKE) -C "$(EXAMPLE_DIR)"
	$(CXX) -std=c++20 -I"$(EXAMPLE_DIR)" example/tb.cpp \
		"$(EXAMPLE_DIR)/libgrhsim_Accumulator.a" -o "$(EXAMPLE_DIR)/sim"
	"$(EXAMPLE_DIR)/sim"
