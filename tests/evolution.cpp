#include "grhsim_Accumulator.hpp"

#include <cstdint>
#include <cstdio>
#include <exception>
#include <string_view>

int main(int argc, char** argv) try {
    // Without arguments, finish once exactly at a block boundary and once mid-block.
    for (unsigned cycles : {32u, 2049u}) {
        if (argc > 1 && cycles == 32) continue;
        GrhSIM_Accumulator::RuntimeOptions options;
        if (argc > 1 && std::string_view(argv[1]) == "--forward")
            options.plusargs.emplace_back("+grhsim-evolution-length=12");
        GrhSIM_Accumulator dut(options);
        dut.init();
        dut.data = 1;
        for (unsigned i = 0; i < cycles; ++i) {
            dut.reset = i == 0;
            dut.clock = false;
            dut.eval();
            dut.clock = true;
            dut.eval();
            if (dut.total != static_cast<std::uint8_t>(i)) return 1;
        }
    }
} catch (const std::exception& error) {
    std::fprintf(stderr, "%s\n", error.what());
    return 2;
}
