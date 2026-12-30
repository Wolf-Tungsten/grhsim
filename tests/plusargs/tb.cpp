#include "grhsim_Args.hpp"
#include "grhsim_ArgsFir.hpp"

#include <cassert>

static void check(GrhSIM_Args& dut, bool supplied) {
    dut.init();
    dut.clock = 0;
    dut.eval();
    dut.clock = 1;
    dut.eval();
    assert(dut.limit == (supplied ? 43 : 19));
    assert(dut.enabled == supplied);
    assert(dut.sampled == supplied);
    assert(dut.guarded == supplied);
    assert(dut.sequential == (supplied ? 249 : 0));
    assert(dut.combined == (supplied ? 125 : 99));
    assert(dut.declared == (supplied ? 43 : 6));
    assert(dut.choice == (supplied ? 14 : 13));
    assert(dut.saved == (supplied ? 43 : 22));
    assert(dut.prior == (supplied ? 125 : 27));
    assert(dut.mode == (supplied ? 5 : 3));
    assert(dut.mask == (supplied ? 0xf3a : 0x123));
    assert(dut.found == supplied);
    assert(dut.step == (supplied ? 249 : 2));
    assert(dut.binary == (supplied ? 9 : 0));
    assert(dut.octal == (supplied ? 125 : 0));
    assert(dut.word == (supplied ? 0x616263 : 0));
    assert(dut.high == (supplied ? 1 : 0));
    assert(dut.rate == (supplied ? 1.25 : 0.5));
    assert(dut.path == (supplied ? "dir/data" : "missing"));
}

int main(int argc, char** argv) {
    GrhSIM_Args::RuntimeOptions options;
    options.plusargs.assign(argv + 1, argv + argc);
    GrhSIM_Args configured(options);
    GrhSIM_ArgsFir fir(options);
    fir.init();
    fir.eval();
    assert(fir.limit == 43);
    options.plusargs.clear();
    GrhSIM_ArgsFir empty(options);
    empty.init();
    empty.eval();
    assert(empty.limit == 17);
    GrhSIM_Args defaults;
    check(configured, true);
    check(defaults, false);
    check(configured, true);
}
