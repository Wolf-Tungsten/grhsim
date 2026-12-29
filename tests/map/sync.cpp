#include "grhsim_Sync.hpp"

#include <cassert>
#include <cstdio>

int main() {
    GrhSIM_Sync dut;
    dut.init(123);
    dut.data = 120;
    dut.en = true;
    dut.wr = true;
    dut.address = 1;
    dut.eval();
    assert(!dut.tied && !dut.tied__bval);
    assert(dut.quotient == 255 && dut.quotient__bval == 255);
    dut.divisor = 4;
    const auto tick = [&] {
        dut.clk = false;
        dut.eval();
        dut.clk = true;
        dut.eval();
    };
    tick();
    assert(dut.quotient == 30 && !dut.quotient__bval);
    assert(dut.result == 255 && dut.result__bval == 255);
    dut.wr = false;
    tick();
    assert(dut.result == 120 && !dut.result__bval);
    dut.en = false;
    dut.address = 2;
    dut.eval();
    assert(dut.result == 120 && !dut.result__bval);
    tick();
    assert(dut.result == 255 && dut.result__bval == 255);
    dut.en = true;
    dut.address = 1;
    tick();
    assert(dut.result == 120 && !dut.result__bval);
    dut.wr = true;
    dut.data__bval = 3;
    tick();
    dut.wr = false;
    tick();
    assert(dut.result == 120 && dut.result__bval == 3);
    std::puts("PASS FIRRTL disabled synchronous read, invalid tie-off and runtime X/Z");
}
