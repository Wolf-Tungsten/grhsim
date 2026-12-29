#include "grhsim_Storage.hpp"

#include <cstdio>
#include <stdexcept>

namespace {
void expect(const char* name, unsigned a, unsigned b, unsigned x, unsigned y) {
    if (a != x || b != y) {
        std::fprintf(stderr, "%s: (%u,%u) expected (%u,%u)\n", name, a, b, x, y);
        throw std::runtime_error("bad storage result");
    }
}
}

int main() {
    GrhSIM_Storage dut;
    dut.init();
    dut.eval();
    expect("init q", dut.q, dut.q__bval, 15, 15);
    expect("init r", dut.r, dut.r__bval, 15, 15);
    dut.en = true;
    dut.data = 10;
    dut.data__bval = 3;
    dut.clk = true;
    dut.eval();
    expect("q", dut.q, dut.q__bval, 10, 3);
    expect("r", dut.r, dut.r__bval, 10, 3);
    dut.clk = false;
    dut.data = 7;
    dut.data__bval = 0;
    dut.addr__bval = 2;
    dut.eval();
    expect("invalid read", dut.r, dut.r__bval, 15, 15);
    dut.clk = true;
    dut.eval();
    dut.addr__bval = 0;
    dut.eval();
    expect("invalid write", dut.r, dut.r__bval, 10, 3);
    dut.en = false;
    for (unsigned a = 0; a < 16; ++a) {
        for (unsigned b = 0; b < 16; ++b) {
            for (unsigned idx = 0; idx < 16; ++idx) {
                dut.addr = idx & 3;
                dut.addr__bval = idx >> 2;
                dut.data = a;
                dut.data__bval = b;
                dut.eval();
                if ((idx & 3) == 3 || idx >= 4) expect("address", dut.r, dut.r__bval, 15, 15);
                expect("sum", dut.sum, dut.sum__bval, b ? 15 : (a + 2) & 15, b ? 15 : 0);
                expect("shift", dut.shifted, dut.shifted__bval,
                       idx >= 4 ? 15 : (a << idx) & 15, idx >= 4 ? 15 : (b << idx) & 15);
                expect("select", dut.selected, dut.selected__bval,
                       idx >= 4 ? 1 : (a >> idx) & 1, idx >= 4 ? 1 : (b >> idx) & 1);
                const bool mismatch = (a ^ 13) & ~b;
                expect("eq", dut.equal, dut.equal__bval, !mismatch, !mismatch && b);
                expect("lt", dut.less, dut.less__bval, b || a < 10, b != 0);
                expect("reduce", dut.reduced, dut.reduced__bval, (a | b) == 15, (a | b) == 15 && b);
                const bool nonzero = (a | b) && idx;
                const bool both = (a & ~b) && ((idx & 3) & ~(idx >> 2));
                expect("and", dut.both, dut.both__bval, nonzero, nonzero && !both);
                const bool uncertain = b && !(a & ~b);
                expect("truth", dut.truth, dut.truth__bval, (a | b) != 0, uncertain);
                expect("inverted", dut.inverted, dut.inverted__bval, !(a & ~b), uncertain);
            }
        }
    }
    std::puts("PASS storage and 4096 vector cases");
}
