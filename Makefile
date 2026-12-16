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
	"$(PYTHON)" -m venv "$(VENV)"
	"$(VENV)/bin/python" -m pip install --verbose --force-reinstall \
		--config-settings=build-dir="$(CURDIR)/build/wolvrix" \
		--config-settings=build.targets=wolvrix_python ./wolvrix
	"$(VENV)/bin/python" -I -c 'import wolvrix; wolvrix.Session().close()'
	@echo 'Activate with: source "$(CURDIR)/$(VENV)/bin/activate"'

submodules:
	git submodule update --init --recursive

TEST_DIR ?= $(CURDIR)/build/test
.PHONY: test
test:
	@mkdir -p "$(TEST_DIR)/tmp"
	PATH="$(CURDIR)/bin:$$PATH" bash tests/cli.sh "$(TEST_DIR)"
	$(MAKE) -C "$(TEST_DIR)/model"
	TMPDIR="$(TEST_DIR)/tmp" $(CXX) -std=c++20 -I"$(TEST_DIR)/model" tests/mixed.cpp \
		"$(TEST_DIR)/model/libgrhsim_top.a" -o "$(TEST_DIR)/check"
	"$(TEST_DIR)/check"
