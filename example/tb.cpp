#include "grhsim_Accumulator.hpp"

#include <cstdint>
#include <cstdio>

int main() {
    GrhSIM_Accumulator dut;
    dut.init();

    auto tick = [&](bool reset, std::uint8_t data) {
        dut.reset = reset;
        dut.data = data;
        dut.clock = false;
        dut.eval();

        dut.clock = true;
        dut.eval();
        std::printf("reset=%d data=%u total=%u\n", reset, unsigned(data), unsigned(dut.total));
    };

    tick(true, 0);
    tick(false, 3);
    tick(false, 7);
    tick(false, 250);  // The 8-bit total wraps from 260 to 4.
    return 0;
}
