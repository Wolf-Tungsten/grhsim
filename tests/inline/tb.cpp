#include "grhsim_Inline.hpp"

#include <cassert>

int main() {
    GrhSIM_Inline dut;
    dut.init();
    dut.clock = 0;
    dut.rst = 0;
    dut.a = 0;
    dut.b = 0;
    dut.eval();
    dut.clock = 1;
    dut.eval();
    assert(dut.result == 42);
    dut.rst = 1;
    dut.eval();
    assert(dut.result == 13);
    dut.rst = 0;
    for (int left = -256; left < 256; ++left) {
        for (int right = -512; right < 512; ++right) {
            dut.a = left & 511;
            dut.b = right & 1023;
            dut.eval();
            const int flippedLeft = left < 0 ? left + 256 : left - 256;
            const int flippedRight = right < 0 ? right + 512 : right - 512;
            assert(dut.direct == ((left * right) & 0x7ffff));
            assert(dut.shifted == ((flippedLeft * flippedRight) & 0x7ffff));
            assert(dut.gates == ((left & 1) * 2 + (right & 1)));
        }
    }
}
