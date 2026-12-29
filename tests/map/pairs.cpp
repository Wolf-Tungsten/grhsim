#include "grhsim_Pairs.hpp"

#include <cassert>
#include <cstdio>

int main() {
    GrhSIM_Pairs m;
    m.init(7);
    m.eval();
    assert(m.q == 255 && m.q__bval == 255);
    m.randomize_initial_x();
    m.eval();
    assert(!m.q__bval);
    const auto initial = m.q;
    for (unsigned mask : {0xf0u, 0u, 0xf0u}) {
        m.clk = false;
        m.eval();
        m.d = 0xac;
        m.d__bval = mask;
        m.clk = true;
        m.eval();
        assert(m.q == 0xac && m.q__bval == mask);
    }
    m.init(7);
    m.eval();
    m.randomize_initial_x();
    m.eval();
    assert(m.q == initial && !m.q__bval);
    std::printf("PASS initialized pair %u and runtime X/Z mask changes\n", unsigned(initial));
}
