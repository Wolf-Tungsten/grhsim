ROOT := $(abspath ..)
BUILD := $(ROOT)/build/wheel
WHEEL_DIR ?= $(BUILD)/dist
WHEEL_PATTERN ?= grhsim-*.whl
VERSION := $(shell sed -n 's/^version = "\(.*\)"/\1/p' pyproject.toml)
WHEEL_BASE ?= grhsim-test:ubuntu22.04-clang22.1.8
WHEEL_BUILDER ?= grhsim-wheel-builder:jammy
WHEEL_AUDITOR ?= grhsim-wheel-auditor:jammy
export CMAKE_BUILD_PARALLEL_LEVEL ?= 4

RUN = docker run --rm --user "$$(id -u):$$(id -g)"
AUDIT = $(RUN) --network none -v "$(CURDIR):/checks:ro" -w /checks

.PHONY: wheel wheel-builder wheel-auditor wheel-audit test-wheel test-wheel-audit release
wheel: wheel-builder wheel-auditor
	$(MAKE) -C "$(ROOT)" submodules
	mkdir -p "$(BUILD)/dist" "$(BUILD)/audit"
	set -eu; stage=$$(mktemp -d "$(BUILD)/stage.XXXXXXXX"); \
	trap 'rm -rf "$$stage"' EXIT; \
	$(RUN) -e HOME=/src/build/wheel -e CMAKE_BUILD_PARALLEL_LEVEL -e CC=clang -e CXX=clang++ \
		-v "$(ROOT):/src:ro" -v "$(BUILD):/src/build/wheel" -w /src/python-wheel \
		-v "$$stage:/wheels" "$(WHEEL_BUILDER)" python3 -m pip wheel \
		--no-build-isolation --no-deps -v -w /wheels/raw .; \
	$(AUDIT) -v "$$stage:/wheels" -v "$(BUILD)/audit:/reports" \
		"$(WHEEL_AUDITOR)" sh -ec '\
			auditwheel repair --plat manylinux_2_35_x86_64 --only-plat -w /wheels /wheels/raw/grhsim-*.whl; \
			python3 -I audit.py'; \
	mv "$$stage"/grhsim-*.whl "$(BUILD)/dist/"

wheel-builder:
	docker build --build-arg BASE="$(WHEEL_BASE)" -t "$(WHEEL_BUILDER)" - < Dockerfile

wheel-auditor:
	docker build --build-arg BASE="$(WHEEL_BASE)" -t "$(WHEEL_AUDITOR)" - < audit.Dockerfile

wheel-audit: wheel-auditor
	@test -d "$(WHEEL_DIR)" || { echo "Missing $(WHEEL_DIR). Run make wheel first." >&2; exit 1; }
	mkdir -p "$(BUILD)/audit"
	$(AUDIT) -v "$(abspath $(WHEEL_DIR)):/wheels:ro" -v "$(BUILD)/audit:/reports" \
		"$(WHEEL_AUDITOR)" python3 -I audit.py

test-wheel-audit: wheel-auditor
	$(AUDIT) "$(WHEEL_AUDITOR)" python3 -B test_audit.py

test-wheel:
	@if test -n "$(UVM_CORE)"; then test -s "$(UVM_CORE)/src/uvm_pkg.sv" || \
		{ echo "Missing $(UVM_CORE)/src/uvm_pkg.sv" >&2; exit 1; }; fi
	set -e; for wheel in "$(abspath $(WHEEL_DIR))"/$(WHEEL_PATTERN); do \
		test -f "$$wheel" || { echo "No GRHSIM wheels in $(WHEEL_DIR)" >&2; exit 1; }; \
		docker run --rm --network none -w /work \
			$(if $(UVM_CORE),-v "$(abspath $(UVM_CORE)):/uvm-core:ro" -e UVM_CORE=/uvm-core) \
			-v "$$wheel:/wheels/$${wheel##*/}:ro" \
			-v "$(ROOT)/tests/inline:/work/tests/inline:ro" \
			-v "$(ROOT)/tests/plusargs:/work/tests/plusargs:ro" \
			-v "$(ROOT)/tests/full-reset:/work/tests/full-reset:ro" \
			-v "$(ROOT)/tests/hier-format:/work/tests/hier-format:ro" \
			-v "$(ROOT)/tests/uvm/dpi_header.c:/work/tests/uvm/dpi_header.c:ro" \
			-v "$(ROOT)/Makefile:/work/Makefile:ro" -v "$(CURDIR)/test-wheel.sh:/test-wheel.sh:ro" \
			"$(WHEEL_BASE)" bash /test-wheel.sh "/wheels/$${wheel##*/}"; \
	done

release: wheel test-wheel-audit
	$(MAKE) test-wheel WHEEL_DIR="$(BUILD)/dist" WHEEL_PATTERN="grhsim-$(VERSION)-*.whl"

.PHONY: package publish-check publish-draft publish test-publish
package: release
	python3 -I publish.py package --build-dir "$(BUILD)"

publish-check publish-draft publish:
	python3 -I publish.py $@

test-publish:
	python3 -B test_publish.py
