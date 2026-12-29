#include "grhsim_Known.hpp"

#include <cstdio>
#include <stdexcept>

namespace {
void check(const char* label, unsigned a, unsigned b, unsigned expected, unsigned mask) {
    if (a != expected || b != mask) {
        std::fprintf(stderr, "%s got (%u,%u), expected (%u,%u)\n", label, a, b, expected, mask);
        throw std::runtime_error("known-value mapping mismatch");
    }
}
}

int main() {
    GrhSIM_Known dut;
    dut.init();
    dut.eval();
    unsigned first = 0, firstMask = 0, second = 0, secondMask = 0;
    for (unsigned i = 0; i < 1024; ++i) {
        dut.clk = false;
        dut.sel = i & 1;
        dut.sel__bval = (i >> 1) & 1;
        dut.data = (i >> 2) & 15;
        dut.data__bval = (i >> 6) & 15;
        dut.eval();
        const unsigned count = i & 15;
        const bool exact = (i & 3) == 1;
        check("count", dut.count, dut.count__bval, count, 0);
        check("exact", dut.exact, dut.exact__bval, exact, 0);
        check("chosen", dut.chosen, dut.chosen__bval, exact ? dut.data : count, exact ? dut.data__bval : 0);
        check("quotient", dut.quotient, dut.quotient__bval, count ? 13 / count : 15, count ? 0 : 15);
        check("remainder", dut.remainder, dut.remainder__bval, count ? 13 % count : 15, count ? 0 : 15);
        check("picked", dut.picked, dut.picked__bval, count >= 4 || (count & 1), count >= 4);
        const bool invalid = dut.data >= 4 || dut.data__bval;
        const bool invalidLow = dut.data__bval & 3;
        check("full index", dut.full_index, dut.full_index__bval, invalid || (dut.data & 1), invalid);
        check("low index", dut.low_index, dut.low_index__bval, invalidLow || (dut.data & 1), invalidLow);
        check("routed", dut.routed, dut.routed__bval, second | secondMask, secondMask);
        unsigned computed = 0, computedMask = 0;
        for (unsigned bit = 1; bit < 16; bit <<= 1) {
            // 0, 1 and X. Both operators consume an input Z as X.
            const int high = (dut.data__bval & bit) ? 2 : bool((dut.data ^ 10) & bit);
            const int low = (count & bit) ? 1 : (secondMask & bit) ? 2 : bool(second & bit);
            const int value = (dut.sel__bval && high != low) ? 2 : dut.sel ? high : low;
            if (value) computed |= bit;
            if (value == 2) computedMask |= bit;
        }
        check("computed", dut.computed, dut.computed__bval, computed, computedMask);
        // An ambiguous selector preserves matching 0/1 bits. Z/Z merges to X.
        const unsigned mergedMask = (second ^ dut.data) | secondMask | dut.data__bval;
        const unsigned next = dut.sel__bval ? (second | mergedMask) : exact ? dut.data : second;
        const unsigned nextMask = dut.sel__bval ? mergedMask : exact ? dut.data__bval : secondMask;
        second = first;
        secondMask = firstMask;
        first = next;
        firstMask = nextMask;
        dut.clk = true;
        dut.eval();
        check("first", dut.first, dut.first__bval, first, firstMask);
        check("second", dut.second, dut.second__bval, second, secondMask);
    }
    std::puts("PASS known feedback and 1024 mixed-state samples");
}
