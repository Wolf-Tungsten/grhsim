#include "grhsim_Check.hpp"

#include <cassert>

int main(int argc, char**) {
    GrhSIM_Check dut;
    dut.init();
    const auto edge = [&](bool clock) {
        dut.clk = clock;
        dut.eval();
        dut.eval();  // A stable clock must not retrigger the assertion.
    };
    dut.valid = argc == 1;
    dut.data = 0;
    dut.ready = false;
    dut.expected = false;
    edge(false);
    edge(true);  // First edge sees q=0, then commits q=1.
    assert(dut.q);
    edge(false); // Non-vacuous implication failure.
    edge(true);  // q=1 now disagrees with expected.
    dut.valid = false;
    dut.eval();
    edge(false); // Vacuous implication success.
    dut.valid = true;
    dut.ready = true;
    dut.expected = true;
    dut.eval();
    edge(true);
    edge(false);
}
