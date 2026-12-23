# Run from a dedicated XiangShan checkout. Keep its pinned Scala Gateway
# and use a GRHSIM-capable DiffTest checkout for the C++ host.
export NOOP_HOME := $(CURDIR)
GRHSIM_HOME ?= $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)
GRHSIM_DIFFTEST ?= $(NOOP_HOME)/difftest
VERIFICATION_LAYERS ?= 1
GRHSIM_FIRRTL_LAYERS ?= Verification.*
CONFIG ?= DefaultConfig
JVM_XMX ?= 82G
WITH_DRAMSIM3 ?= 0
EMU_TRACE ?= 0
EMU_SNAPSHOT ?= 0
COMMON := WITH_CHISELDB=0 WITH_CONSTANTIN=0 NUM_CORES=1 WITH_DRAMSIM3=$(WITH_DRAMSIM3)

.PHONY: emu rtl from-firrtl check-host
emu: rtl
	$(MAKE) -f "$(firstword $(MAKEFILE_LIST))" from-firrtl

check-host:
	@test -f "$(GRHSIM_DIFFTEST)/grhsim.mk" || { echo "Set GRHSIM_DIFFTEST to a DiffTest checkout with grhsim.mk" >&2; exit 1; }

# Chisel flags do not appear in the prerequisites of SimTop.fir.
rtl: check-host
	$(MAKE) -B sim-chirrtl $(COMMON) CONFIG=$(CONFIG) JVM_XMX=$(JVM_XMX) VERIFICATION_LAYERS=$(VERIFICATION_LAYERS)

from-firrtl: check-host
	$(MAKE) -C "$(GRHSIM_DIFFTEST)" emu $(COMMON) GRHSIM=1 CHISEL_TARGET=chirrtl \
		GRHSIM_BIN="$(GRHSIM_HOME)/bin/grhsim" GRHSIM_FIRRTL_LAYERS="$(GRHSIM_FIRRTL_LAYERS)" \
		VSRC_DIR="$(NOOP_HOME)/difftest/src/test/vsrc/common" EMU_TRACE=$(EMU_TRACE) EMU_SNAPSHOT=$(EMU_SNAPSHOT)
