#include "grhsim_Decoder.hpp"

#include <array>
#include <cstdint>
#include <cstdio>
#include <stdexcept>

namespace {
enum Bit : unsigned { Zero, One, Z, X };

Bit invert(Bit v) { return v == Zero ? One : v == One ? Zero : X; }

struct Word {
    std::uint64_t a = 0, b = 0;
    void put(unsigned i, Bit v) {
        a |= std::uint64_t(v & 1) << i;
        b |= std::uint64_t(v >> 1) << i;
    }
};

// Evaluate individual literals without using the decoder's word masks.
template<std::size_t N>
void check(unsigned sample, const char* name, unsigned a, unsigned b, const std::array<Bit, N>& lanes) {
    bool zero = false, one = false, unknown = false;
    for (Bit lane : lanes) {
        zero |= lane == Zero;
        one |= lane == One;
        unknown |= lane == X || lane == Z;
    }
    const Bit all = zero ? Zero : unknown ? X : One;
    const Bit any = one ? One : unknown ? X : Zero;
    Word expected;
    expected.put(3, all);
    expected.put(2, any);
    expected.put(1, invert(all));
    expected.put(0, invert(any));
    if (a == expected.a && b == expected.b) return;
    std::fprintf(stderr, "sample %u %s got %x/%x expected %x/%x\n", sample, name, a, b,
                 unsigned(expected.a), unsigned(expected.b));
    throw std::runtime_error("decoder mismatch");
}
} // namespace

int main() {
    GrhSIM_Decoder dut;
    dut.init();
    // Exercise each four-state combination of the eight selected field bits.
    // Finish with single-bit changes over both all-zero and all-one words.
    for (unsigned sample = 0; sample < 65536 + 512; ++sample) {
        std::array<Bit, 8> d;
        for (unsigned i = 0; i < d.size(); ++i)
            d[i] = Bit(((sample >> i) & 1) | (((sample >> (8 + i)) & 1) << 1));
        const auto field = [&](unsigned index, unsigned width, auto& a, auto& b) {
            Word value;
            value.put(width - 1, d[index]);
            value.put(0, d[index + 1]);
            for (unsigned i = 1; i + 1 < width; ++i) value.put(i, d[(index + i + 2) % 8]);
            a = value.a;
            b = value.b;
        };
        field(0, 3, dut.nf, dut.nf__bval);
        field(2, 3, dut.lmul, dut.lmul__bval);
        field(4, 3, dut.sew, dut.sew__bval);
        field(6, 32, dut.instr, dut.instr__bval);
        std::array<Bit, 64> wide;
        Word word;
        for (unsigned i = 0; i < wide.size(); ++i) {
            if (sample < 65536) wide[i] = d[(i + 2 * (i / 32)) % 8];
            else {
                const unsigned pattern = sample - 65536;
                const Bit background = pattern & 64 ? One : Zero;
                wide[i] = i == (pattern & 63) ? Bit(pattern >> 7) : background;
            }
            word.put(i, wide[i]);
        }
        dut.word = word.a;
        dut.word__bval = word.b;
        dut.extra = d[4] & 1;
        dut.extra__bval = d[4] >> 1;
        dut.eval();
        check(sample, "mixed", dut.mixed, dut.mixed__bval,
              std::array{d[0], invert(d[1]), d[2], invert(d[3]), d[4], invert(d[5]), d[6], invert(d[7])});
        check(sample, "repeated", dut.repeated, dut.repeated__bval,
              std::array{d[0], d[0], d[4], invert(d[5]), d[6], invert(d[7])});
        check(sample, "conflict", dut.conflict, dut.conflict__bval,
              std::array{d[0], invert(d[0]), d[4], invert(d[5]), d[6], invert(d[7])});
        check(sample, "sparse", dut.sparse, dut.sparse__bval,
              std::array{wide[63], invert(wide[61]), wide[32], wide[0]});
        check(sample, "full", dut.full, dut.full__bval, wide);
        check(sample, "overflow", dut.overflow, dut.overflow__bval,
              std::array{d[4], invert(wide[63]), wide[32], wide[0]});
    }
    std::puts("PASS 65536 four-state static decoder combinations and 512 single-bit word probes");
}
