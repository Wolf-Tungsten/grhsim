#include "grhsim_Guarded.hpp"

#include <cassert>
#include <cstdint>
#include <cstdio>

static unsigned reads, writes;
extern "C" std::int32_t guarded_read(std::int32_t index) {
    assert(index == 120);
    return 1000 + ++reads;
}
extern "C" void guarded_write(std::int32_t value) {
    assert(value == (writes ? 1000 + writes : 0));
    ++writes;
}

static void run(GrhSIM_Guarded& dut, bool external) {
    reads = writes = 0;
    dut.init();
    dut.data = 120;
    dut.divisor = 4;
    dut.en = true;
    dut.eval();
    assert(!dut.using_fallback() && dut.powerup__bval == 255);
    for (unsigned i = 1; i <= 100; ++i) {
        dut.clk = false;
        dut.eval();
        dut.clk = true;
        dut.eval();
        assert(!dut.using_fallback());
        assert(dut.q == 30 && !dut.q__bval && dut.delayed__bval == (i == 1 ? 255 : 0));
        assert(reads == i && writes == i && dut.stamp == 1000 + i);
    }
    dut.clk = false;
    dut.en = false;
    dut.divisor = 0;
    dut.eval();
    assert(dut.quotient__bval == 255 && !dut.using_fallback());
    dut.clk = true;
    dut.eval();
    assert(!dut.using_fallback() && !dut.q__bval);
    dut.clk = false;
    dut.en = true;
    dut.eval();
    if (external) {
        dut.divisor = 4;
        dut.divisor__bval = 4;
        dut.eval();
        assert(dut.using_fallback() && dut.quotient__bval == 255);
    }
    dut.clk = true;
    dut.eval();
    assert(dut.using_fallback() && dut.q__bval == 255 && dut.r == 30 && !dut.r__bval);
    assert(reads == 102 && writes == 102 && dut.stamp == 1102 && dut.previous == 1101);
    dut.clk = false;
    dut.divisor = 6;
    dut.divisor__bval = 0;
    dut.eval();
    dut.clk = true;
    dut.eval();
    assert(dut.q == 20 && !dut.q__bval && dut.r__bval == 255);
    assert(reads == 103 && writes == 103 && dut.stamp == 1103 && dut.previous == 1102);
}

int main() {
    GrhSIM_Guarded dut;
    run(dut, false);
    run(dut, true);
    std::puts("PASS guarded X write, late external Z, reset and DPI replay");
}
