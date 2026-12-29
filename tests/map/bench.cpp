#include "grhsim_MapProbe.hpp"

#include <chrono>
#include <cstdio>

int main() {
    GrhSIM_MapProbe dut;
    dut.init();
    const auto start = std::chrono::steady_clock::now();
    unsigned sum = 0;
    for (unsigned i = 0; i < 4000000; ++i) {
        dut.a = (i >> 1) & 1;
        dut.b = (i >> 2) & 1;
        dut.clk = i & 1;
        dut.eval();
        sum += dut.pos + dut.neg + dut.sel;
    }
    const auto elapsed = std::chrono::duration<double>(std::chrono::steady_clock::now() - start);
    std::printf("checksum=%u Meval/s=%.2f\n", sum, 4 / elapsed.count());
    return sum != 62000000;
}
