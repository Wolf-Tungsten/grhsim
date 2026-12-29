#include "grhsim_MapProbe.hpp"

#include <cstdio>
#include <stdexcept>

namespace {
enum Bit : unsigned { Zero, One, Z, X };

void check(const char* label, unsigned a, unsigned b, unsigned expected) {
    if ((a | (b << 1)) != expected) {
        std::fprintf(stderr, "%s got (%u,%u), expected %u\n", label, a, b, expected);
        throw std::runtime_error("incorrect mapped output");
    }
}

void drive(GrhSIM_MapProbe& dut, unsigned clk, unsigned a, unsigned b) {
    dut.clk = clk & 1;
    dut.clk__bval = clk >> 1;
    dut.a = a & 1;
    dut.a__bval = a >> 1;
    dut.b = b & 1;
    dut.b__bval = b >> 1;
    dut.eval();
}
} // namespace

int main() {
    for (unsigned from = 0; from < 4; ++from) {
        for (unsigned to = 0; to < 4; ++to) {
            GrhSIM_MapProbe dut;
            dut.init();
            drive(dut, from, 0, 0);
            if (dut.pos || dut.neg || dut.pos__bval || dut.neg__bval)
                throw std::runtime_error("first eval must seed history");
            const bool rise = (from == Zero && to != Zero) || (from >= Z && to == One);
            const bool fall = (from == One && to != One) || (from >= Z && to == Zero);
            for (unsigned a = 0; a < 4; ++a) {
                for (unsigned b = 0; b < 4; ++b) {
                    drive(dut, to, a, b);
                    if (dut.pos != rise || dut.neg != fall || dut.pos__bval || dut.neg__bval) {
                        std::fprintf(stderr, "edge %u -> %u pos=%u neg=%u\n", from, to, dut.pos, dut.neg);
                        return 1;
                    }
                    const bool unknown = a >= Z || b >= Z;
                    check("and", dut.band, dut.band__bval, !a || !b ? Zero : unknown ? X : One);
                    check("or", dut.bor, dut.bor__bval, a == One || b == One ? One : unknown ? X : Zero);
                    check("xor", dut.bxor, dut.bxor__bval, unknown ? X : a ^ b);
                    check("not", dut.inv, dut.inv__bval, a >= Z ? X : !a);
                    check("eq", dut.eq, dut.eq__bval, unknown ? X : a == b);
                    check("same", dut.same, dut.same__bval, a == b);
                    const unsigned merged = !unknown && a == b ? a : X;
                    check("sel", dut.sel, dut.sel__bval, to == One ? a : to == Zero ? b : merged);
                    if (dut.literal != 10 || dut.literal__bval != 3)
                        throw std::runtime_error("literal encoding");
                }
            }
        }
    }
    std::puts("PASS 16 clock transitions, 256 samples");
}
