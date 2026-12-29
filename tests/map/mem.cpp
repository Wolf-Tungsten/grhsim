#include "grhsim_Mem.hpp"
#include <cassert>
int main() {
    GrhSIM_Mem m;
    m.init();
    m.reset = true;
    m.eval();
    assert(m.result__bval == 255);
    assert(m.q == 17 && !m.q__bval);
    m.reset = false;
    m.enable = true;
    m.data = 0xab;
    m.data__bval = 0x3c;
    m.clock = true;
    m.eval();
    assert(m.q == 0xab && m.q__bval == 0x3c);
    assert(m.result == m.q && m.result__bval == m.q__bval);
    m.address__bval = 1;
    m.eval();
    assert(m.result == 255 && m.result__bval == 255);
}
