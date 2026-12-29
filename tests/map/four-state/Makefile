.DEFAULT_GOAL := check
RELEASE := $(abspath ../../..)
GRHSIM_BIN ?= $(RELEASE)/bin/grhsim
SVVM_BUILD ?= $(RELEASE)/build/wolvrix
SVVM_BIN ?= $(abspath $(SVVM_BUILD))/bin/svvm
SVVM_SEED_TEST = "$(SVVM_BIN)" --single-unit --top seed_tb "$(CURDIR)/InitSeed.sv"
FIRTOOL ?= firtool
MAP_DIR ?= $(RELEASE)/build/map-four-state
OUT := $(abspath $(MAP_DIR))
export TMPDIR := $(OUT)
MODEL := $(OUT)/model
RTL := $(CURDIR)/Alignment.sv $(CURDIR)/tb.sv
ifeq ($(origin CXX),default)
CXX := clang++
endif

.PHONY: check-firtool
check-firtool:
	@mkdir -p "$(OUT)"
	"$(FIRTOOL)" -O=release ../Mem.fir -o "$(OUT)/Mem.sv"
	@awk '/^module / { stage = /^module Stage\(/; quiet = /^module Quiet\(/ } \
	    stage && /held = .*_RANDOM/ { init = 1 } \
	    quiet && /assign result = 64.h0;/ { zero = 1 } \
	    /^  Stage tied / { tied = 1 } /^  Stage gated / { gated = 1 } \
	    END { if (!(init && zero && tied && gated)) exit 1 }' "$(OUT)/Mem.sv"
	@echo "PASS firtool retains both Stage instances and folds Quiet to zero"

.PHONY: check check-models candidate candidate-packed power-candidate power-legacy driven-candidate
.PHONY: initial-x-candidate logic-dpi-candidate nba-candidate host-candidate
.PHONY: chain-candidate first-edge-candidate wide-port-candidate
check: check-models check-init-seed initial-x-candidate power-candidate power-legacy driven-candidate \
       nba-candidate logic-dpi-candidate host-candidate chain-candidate first-edge-candidate wide-port-candidate
	test "$$(wc -l <"$(LOGIC_DPI)/svvm.trace")" -eq 12
	test "$$(wc -l <"$(HOST)/svvm.trace")" -eq 16
	awk '$$2 != $$3 {exit 1} END {if (NR != 8) exit 1}' "$(NBA)/svvm.trace"
	cmp "$(NBA)/svvm.region" "$(NBA)/svvm-init.region"
	cmp "$(LOGIC_DPI)/svvm.trace" "$(LOGIC_DPI)/svvm-init.trace"
	cmp "$(HOST)/svvm.trace" "$(HOST)/svvm-init.trace"
	cmp "$(NBA)/svvm.trace" "$(NBA)/svvm-init.trace"
	cmp "$(NBA)/svvm.trace" "$(NBA)/stub.trace"
	cmp "$(NBA)/svvm-init.trace" "$(NBA)/stub-init.trace"

PACK_FLAGS ?= --no-packed-logic
check-models: candidate candidate-packed
	! grep -q 'grhsim_packed::apply' "$(MODEL)/"*_tu*.cpp
	grep -q 'grhsim_packed::apply' "$(OUT)/packed/model/"*_tu*.cpp
	cmp "$(OUT)/svvm.trace" "$(OUT)/packed/svvm.trace"

candidate-packed:
	$(MAKE) candidate MAP_DIR="$(OUT)/packed" PACK_FLAGS=--packed-logic

candidate:
	@mkdir -p "$(OUT)"
	$(GRHSIM_BIN) --top-module Alignment $(PACK_FLAGS) --logic-domain 4state --Mdir "$(MODEL)" Alignment.sv
	$(MAKE) -C "$(MODEL)" CXX="$(CXX)" CPPFLAGS=-fPIC
	$(CXX) -std=c++20 -fPIC -shared -I"$(RELEASE)/wolvrix/include" -I"$(MODEL)" \
		adapter.cpp dpi.cpp "$(MODEL)/libgrhsim_Alignment.a" -o "$(OUT)/model.so"
	cd "$(OUT)" && "$(SVVM_BIN)" --single-unit --timescale 1ns/1ns --top tb_top \
		--dut tb_top.dut --sv-lib ./model.so $(RTL) >svvm.log 2>&1
	grep -x DONE "$(OUT)/svvm.log"
	grep '^OBS ' "$(OUT)/svvm.log" >"$(OUT)/svvm.trace"
	test "$$(wc -l <"$(OUT)/svvm.trace")" -eq 520

# Pure interpreter checks. No external simulator or model library required.
.PHONY: check-init-seed
check-init-seed:
	@mkdir -p "$(OUT)/seed"
	@set -eu; cd "$(OUT)/seed"; \
	$(SVVM_SEED_TEST) >default.log; \
	grep '^RNG ' default.log >rng; \
	for seed in 0 18446744073709551615 4294967296; do \
	  $(SVVM_SEED_TEST) --init-seed $$seed -- +randomized >$$seed.log; \
	  grep '^INIT ' $$seed.log >$$seed.init; \
	  grep '^RNG ' $$seed.log | cmp - rng; \
	done; \
	$(SVVM_SEED_TEST) --init-seed 0 -- +randomized >repeat.log; \
	cmp repeat.log 0.log; \
	if cmp -s 0.init 4294967296.init; then exit 1; fi; \
	$(SVVM_SEED_TEST) -DEXTRA_DECLARATION --seed 19 --init-seed 0 -- +randomized >other.log; \
	grep '^INIT ' other.log | cmp - 0.init; \
	grep '^RNG ' other.log >other.rng; \
	if cmp -s other.rng rng; then exit 1; fi; \
	for bad in -1 18446744073709551616 1x '' '1 --init-seed 2'; do \
	  if $(SVVM_SEED_TEST) --init-seed $$bad >invalid.log 2>&1; then exit 1; fi; \
	  grep -Eq 'invalid unsigned integer|expected one --init-seed integer' invalid.log; \
	done
	@echo "PASS SVVM independent static initialization"

POWER := $(OUT)/power
POWER_RTL := $(CURDIR)/PowerAlignment.sv $(CURDIR)/power_tb.sv

power-candidate: RUN_DIR := $(POWER)
power-candidate: POWER_DUT := --randomize-initial-x
power-candidate: POWER_TB := --initial-x-seed 1
power-candidate: POWER_ADAPTER := -DPOWER_RESIDUAL_X
power-legacy: RUN_DIR := $(POWER)/legacy
power-legacy: POWER_DUT := --randomize-uninitialized
power-legacy: POWER_TB := --init-seed 1
power-candidate power-legacy:
	@mkdir -p "$(RUN_DIR)"
	$(GRHSIM_BIN) --top-module PowerAlignment --logic-domain 4state $(POWER_DUT) \
		--Mdir "$(RUN_DIR)/model" PowerAlignment.sv
	$(MAKE) -C "$(RUN_DIR)/model" CXX="$(CXX)" CPPFLAGS=-fPIC
	$(CXX) -std=c++20 -fPIC -shared $(POWER_ADAPTER) -I"$(RELEASE)/wolvrix/include" -I"$(RUN_DIR)/model" \
		power_adapter.cpp "$(RUN_DIR)/model/libgrhsim_PowerAlignment.a" -o "$(RUN_DIR)/model.so"
	cd "$(RUN_DIR)" && "$(SVVM_BIN)" --single-unit --timescale 1ns/1ns --top power_tb \
		$(POWER_TB) --dut power_tb.dut --sv-lib ./model.so $(POWER_RTL) >svvm.log 2>&1
	grep -x 'POWER DONE' "$(RUN_DIR)/svvm.log"
	grep '^POWER ' "$(RUN_DIR)/svvm.log" >"$(RUN_DIR)/svvm.trace"

DRIVEN := $(OUT)/driven
DRIVEN_RTL := $(CURDIR)/Driven.sv $(CURDIR)/driven_tb.sv
DRIVEN_HOOK ?= 0
ifeq ($(DRIVEN_HOOK),1)
DRIVEN_FLAGS_DUT := --randomize-initial-x
DRIVEN_FLAGS_ADAPTER := -DDRIVEN_HOOK
endif
DRIVEN_SVVM = "$(SVVM_BIN)" --single-unit --timescale 1ns/1ns --top driven_tb \
	--dut driven_tb.wrapper.dut --sv-lib ./model.so $(DRIVEN_RTL)
driven-candidate:
	@mkdir -p "$(DRIVEN)"
	$(GRHSIM_BIN) --top-module Driven --logic-domain 4state $(DRIVEN_FLAGS_DUT) \
		--Mdir "$(DRIVEN)/model" Driven.sv
	$(MAKE) -C "$(DRIVEN)/model" CXX="$(CXX)" CPPFLAGS=-fPIC
	$(CXX) -std=c++20 -fPIC -shared -I"$(RELEASE)/wolvrix/include" -I"$(DRIVEN)/model" \
		$(DRIVEN_FLAGS_ADAPTER) driven_adapter.cpp "$(DRIVEN)/model/libgrhsim_Driven.a" -o "$(DRIVEN)/model.so"
	@set -eu; cd "$(DRIVEN)"; \
	$(DRIVEN_SVVM) >default.log 2>&1; \
	$(DRIVEN_SVVM) --initial-x-seed 1 >svvm.log 2>&1; \
	for mode in default svvm; do \
		grep '^DRV ' $$mode.log >$$mode.trace; \
		sed -n 's/^DRIVEN //p' $$mode.log >$$mode.events; \
	done

IX := $(OUT)/initial-x
IX_SVVM = "$(SVVM_BIN)" --single-unit --timescale 1ns/1ns --top initial_x_tb "$(CURDIR)/InitialX.sv"
initial-x-candidate:
	@mkdir -p "$(IX)"
	@set -eu; cd "$(IX)"; \
	$(IX_SVVM) >default.log 2>&1; \
	$(IX_SVVM) --initial-x-seed 1 >svvm.log 2>&1; \
	grep '^IX ' default.log >default.trace; \
	grep '^IX ' svvm.log >svvm.trace; \
	$(IX_SVVM) --initial-x-seed 1 --seed 19 >repeat.log 2>&1; \
	grep '^IX ' repeat.log | cmp - svvm.trace; \
	for seed in 0 18446744073709551615; do \
	  $(IX_SVVM) --initial-x-seed $$seed >$$seed.log 2>&1; \
	  grep '^IX ' $$seed.log >$$seed.trace; \
	  if cmp -s $$seed.trace svvm.trace; then exit 1; fi; \
	done; \
	for bad in -1 18446744073709551616 1x '' '1 --initial-x-seed 2' '1 --init-seed 2'; do \
	  if $(IX_SVVM) --initial-x-seed $$bad >invalid.log 2>&1; then exit 1; fi; \
	  grep -Eq 'invalid unsigned integer|expected one .*--initial-x-seed integer' invalid.log; \
	done

NBA := $(OUT)/nba
NBA_RTL := $(CURDIR)/NbaPass.sv $(CURDIR)/nba_tb.sv
LOGIC_DPI := $(OUT)/logic-dpi
LOGIC_RTL := $(CURDIR)/NbaPass.sv $(CURDIR)/LogicDpi.sv
logic-dpi-candidate:
	@mkdir -p "$(LOGIC_DPI)"
	$(GRHSIM_BIN) --top-module NbaPass --logic-domain 4state --Mdir "$(LOGIC_DPI)/model" NbaPass.sv
	$(MAKE) -C "$(LOGIC_DPI)/model" CXX="$(CXX)" CPPFLAGS=-fPIC
	$(CXX) -std=c++20 -fPIC -shared -I"$(RELEASE)/wolvrix/include" -I"$(LOGIC_DPI)/model" \
		-I"$(RELEASE)/include" -DDUT_PATH='"logic_dpi_tb.dut"' nba_adapter.cpp logic_dpi.cpp \
		"$(LOGIC_DPI)/model/libgrhsim_NbaPass.a" -o "$(LOGIC_DPI)/model.so"
	@set -eu; cd "$(LOGIC_DPI)"; for mode in svvm svvm-init; do \
		flags=""; if test "$$mode" = svvm-init; then flags="--initial-x-seed 1"; fi; \
		"$(SVVM_BIN)" --single-unit --timescale 1ns/1ns --top logic_dpi_tb --dut logic_dpi_tb.dut \
		    --sv-lib ./model.so $(LOGIC_RTL) $$flags >$$mode.log 2>&1; \
		grep -x 'LOGIC DPI DONE' $$mode.log; grep '^DPI ' $$mode.log >$$mode.trace; \
	done

NBA_SVVM = "$(SVVM_BIN)" --single-unit --timescale 1ns/1ns --top nba_tb \
	--dut nba_tb.dut --sv-lib ./model.so $(NBA_RTL)
$(NBA)/model.so: NbaPass.sv nba_adapter.cpp Makefile
	@mkdir -p "$(NBA)"
	$(GRHSIM_BIN) --top-module NbaPass --logic-domain 4state --Mdir "$(NBA)/model" NbaPass.sv
	$(MAKE) -C "$(NBA)/model" CXX="$(CXX)" CPPFLAGS=-fPIC
	$(CXX) -std=c++20 -fPIC -shared -I"$(RELEASE)/wolvrix/include" -I"$(NBA)/model" \
		nba_adapter.cpp "$(NBA)/model/libgrhsim_NbaPass.a" -o "$(NBA)/model.so"
nba-candidate: $(NBA)/model.so
	@set -eu; cd "$(NBA)"; \
	$(NBA_SVVM) >svvm.log 2>&1; \
	$(NBA_SVVM) --initial-x-seed 1 >svvm-init.log 2>&1; \
	$(NBA_SVVM) -DPORTS_ONLY >stub.log 2>&1; \
	$(NBA_SVVM) -DPORTS_ONLY --initial-x-seed 1 >stub-init.log 2>&1; \
	for mode in svvm svvm-init stub stub-init; do \
		grep -x 'NBA DONE' $$mode.log; \
		grep '^NBA 1' $$mode.log >$$mode.trace; \
		grep '^REGION ' $$mode.log >$$mode.region; \
	done
	grep -x 'NBA INIT 0' "$(NBA)/svvm.log"
	grep -x 'NBA INIT 1' "$(NBA)/svvm-init.log"
	grep -x 'NBA INIT 0' "$(NBA)/stub.log"
	grep -x 'NBA INIT 1' "$(NBA)/stub-init.log"
	awk '/^REGION zero / {ok = ($$3 ~ /^101zx01zx/)} END {exit !ok}' "$(NBA)/stub.region"

CHAIN_RTL := $(CURDIR)/NbaPass.sv $(CURDIR)/chain_tb.sv
CHAIN_SVVM = "$(SVVM_BIN)" --single-unit --timescale 1ns/1ns --top nba_tb \
	--dut nba_tb.dut --sv-lib "$(NBA)/model.so" $(CHAIN_RTL)
chain-candidate: $(NBA)/model.so
	@mkdir -p "$(NBA)/chain"
	@set -eu; cd "$(NBA)/chain"; \
	$(CHAIN_SVVM) >svvm.log 2>&1; \
	$(CHAIN_SVVM) --initial-x-seed 1 >svvm-init.log 2>&1; \
	for mode in svvm svvm-init; do grep '^CHAIN ' $$mode.log >$$mode.trace; done; \
	test "$$(wc -l <svvm.trace)" -eq 6; cmp svvm.trace svvm-init.trace; \
	if timeout 10 $(CHAIN_SVVM) -DOSCILLATE >unstable.log 2>&1; then exit 1; fi; \
	grep -F 'DUT continuous outputs did not settle' unstable.log

HOST := $(OUT)/logic-host
HOST_RTL := $(CURDIR)/LogicHost.sv $(CURDIR)/logic_host_tb.sv
host-candidate:
	@mkdir -p "$(HOST)"
	$(GRHSIM_BIN) --top-module LogicHost --logic-domain 4state --Mdir "$(HOST)/model" LogicHost.sv
	$(MAKE) -C "$(HOST)/model" CXX="$(CXX)" CPPFLAGS=-fPIC
	$(CXX) -std=c++20 -fPIC -shared -I"$(RELEASE)/wolvrix/include" -I"$(HOST)/model" \
		-I"$(RELEASE)/include" host_adapter.cpp logic_host.cpp "$(HOST)/model/libgrhsim_LogicHost.a" -o "$(HOST)/model.so"
	@set -eu; cd "$(HOST)"; for mode in svvm svvm-init; do \
		flags=""; if test "$$mode" = svvm-init; then flags="--initial-x-seed 1"; fi; \
		"$(SVVM_BIN)" --single-unit --timescale 1ns/1ns --top logic_host_tb --dut logic_host_tb.dut \
		    --sv-lib ./model.so $(HOST_RTL) $$flags >$$mode.log 2>&1; \
		grep -x 'LOGIC HOST DONE' $$mode.log; grep '^HOST ' $$mode.log >$$mode.trace; \
	done

FIRST_EDGE_RTL := $(CURDIR)/NbaPass.sv $(CURDIR)/first_edge_tb.sv
first-edge-candidate: $(NBA)/model.so
	@set -eu; for mode in driven static; do \
		dir="$(NBA)/first-$$mode"; mkdir -p "$$dir"; cd "$$dir"; \
		flags=""; if test "$$mode" = static; then flags=-DSTATIC_CLOCK; fi; \
		"$(SVVM_BIN)" --single-unit --timescale 1ns/1ns --top nba_tb --dut nba_tb.dut \
		    --sv-lib "$(NBA)/model.so" $$flags $(FIRST_EDGE_RTL) >svvm.log 2>&1; \
		grep '^EDGE ' svvm.log >svvm.trace; test "$$(wc -l <svvm.trace)" -eq 4; \
		grep -x 'EDGE settled 110zx01x010zx01xx' svvm.trace; \
	done

WIDE := $(OUT)/wide-port
WIDE_RTL := $(CURDIR)/WidePort.sv $(CURDIR)/wide_port_tb.sv
$(WIDE)/model.so: WidePort.sv wide_port_adapter.cpp Makefile
	@mkdir -p "$(WIDE)"
	$(GRHSIM_BIN) --top-module WidePort --logic-domain 4state --Mdir "$(WIDE)/model" WidePort.sv
	$(MAKE) -C "$(WIDE)/model" CXX="$(CXX)" CPPFLAGS=-fPIC
	$(CXX) -std=c++20 -fPIC -shared -I"$(RELEASE)/wolvrix/include" -I"$(WIDE)/model" \
		wide_port_adapter.cpp "$(WIDE)/model/libgrhsim_WidePort.a" -o "$@"

wide-port-candidate: $(WIDE)/model.so
	cd "$(WIDE)" && "$(SVVM_BIN)" --single-unit --timescale 1ns/1ns --top wide_port_tb \
		--dut wide_port_tb.dut --partition v1.json $(WIDE_RTL) >v1.log 2>&1
	@grep -Eq '"width" *: *130[,}]' "$(WIDE)/v1.json"
	cd "$(WIDE)" && "$(SVVM_BIN)" --single-unit --timescale 1ns/1ns --top wide_port_tb \
		--dut wide_port_tb.dut --sv-lib ./model.so $(WIDE_RTL) >svvm.log 2>&1
	grep -x 'WIDE DONE' "$(WIDE)/svvm.log"
	grep -E '^WIDE (drive|before|edge) ' "$(WIDE)/svvm.log" >"$(WIDE)/svvm.trace"
	test "$$(wc -l <"$(WIDE)/svvm.trace")" -eq 159
