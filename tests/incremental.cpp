#include "grhsim_Top.hpp"

#include <cassert>

int main() {
    GrhSIM_Top dut;
    dut.init();
    auto tick = [&] {
        dut.clock = 0;
        dut.eval();
        dut.clock = 1;
        dut.eval();
    };
    dut.rst = 1;
    dut.data = 0;
    tick();
    assert(dut.out == 0);
    dut.rst = 0;
    for (unsigned data = 0; data < 256; ++data) {
        dut.data = data;
        tick();
        assert(dut.out == (data ^ 255u));
    }
    dut.rst = 1;
    dut.data = 42;
    tick();
    assert(dut.out == 0);
}
