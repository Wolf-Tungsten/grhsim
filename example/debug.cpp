#include "grhsim_Accumulator.hpp"

#include <cassert>
#include <cstdint>

int main() {
    GrhSIM_Accumulator dut;
    dut.init();
    GrhSIM_Accumulator::Debug debug(dut);
    debug.configure_waveform(true, "accumulator.fst");
    for (std::uint64_t t = 0; t < 6; ++t) {
        dut.clock = t % 2;
        dut.reset = t < 2;
        dut.data = 3;
        debug.eval();
        debug.dump_waveform(t);
        assert(dut.total == 3 * (t < 3 ? 0 : (t - 1) / 2));
    }
    debug.configure_waveform(false);
    debug.write_coverage("coverage.tsv");
}
