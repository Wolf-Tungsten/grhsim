#include "grhsim_Array.hpp"
#include <cassert>
int main() {
    GrhSIM_Array m;
    m.init();
    m.enable = true;
    m.data = 0x56;
    for (int addr = 0; addr < 4; ++addr)
        for (int mask = 0; mask < 4; ++mask)
            for (int rd = 0; rd < 3; ++rd) {
                m.address = addr;
                m.address__bval = mask;
                m.rd = rd;
                m.eval();
                bool hit = !((addr ^ rd) & ~mask);
                int b = hit && mask ? rd ^ m.data : 0;
                int a = hit ? m.data | b : rd;
                assert(m.result == a && m.result__bval == b);
            }
}
