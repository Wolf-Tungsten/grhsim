#include "grhsim_Wildcards.hpp"

#include <cstdio>

int main() {
    GrhSIM_Wildcards dut;
    dut.init();
    for (unsigned x = 0; x < 16; ++x) {
        for (unsigned y = 0; y < 16; ++y) {
            dut.x = x;
            dut.y = y;
            dut.eval();
            const bool match = (x & 10) == 8;
            const unsigned member = match ? 1 : x >= 2 && x <= 6 ? 2 : x == y ? 3 : 0;
            const unsigned expected = ((x >= 14) << 11) | (((x & 14) == 2) << 10) |
                                      (((x & 6) != 4) << 9) | (1u << 8) | (1u << 7) |
                                      (((x & 14) == 2) << 6) | (match << 5) | (((x & 6) == 4) << 4) | (member << 2) |
                                      ((match || x == y) << 1) | match;
            if (dut.result != expected) {
                std::printf("x=%u y=%u result=%u expected=%u\n", x, y, unsigned(dut.result), expected);
                return 1;
            }
        }
    }
    std::puts("PASS two-state wildcard comparisons and case priority for 256 input pairs");
}
