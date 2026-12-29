#include "grhsim_Feedback.hpp"

#include <cassert>
#include <cstdio>

int main() {
    GrhSIM_Feedback m;
    m.init();
    for (unsigned n = 0; n < 1024; ++n) {
        m.seed = n & 1;
        m.seed__bval = (n >> 1) & 1;
        m.force_one = (n >> 2) & 15;
        m.force_one__bval = (n >> 6) & 15;
        m.eval();
        unsigned prev = m.seed__bval ? 2 : unsigned(m.seed);
        for (unsigned i = 0; i < 4; ++i) {
            const unsigned other = (m.force_one__bval >> i) & 1 ? 2 : (m.force_one >> i) & 1;
            if (prev == 0 || other == 1) prev = 1;
            else if (prev == 2 || other == 2) prev = 2;
            else prev = 0;
            assert(((m.q >> i) & 1) == (prev != 0));
            assert(((m.q__bval >> i) & 1) == (prev == 2));
        }
    }
    std::puts("PASS 1024 acyclic bit chains with word-level feedback");
}
