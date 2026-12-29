#include "grhsim_Tree.hpp"

#include <cinttypes>
#include <cstdio>
#include <stdexcept>

namespace {
enum Bit : unsigned { Zero, One, Z, X };

Bit invert(Bit v) { return v == Zero ? One : v == One ? Zero : X; }

Bit both(Bit a, Bit b) {
    if (a == Zero || b == Zero) return Zero;
    return a == One && b == One ? One : X;
}

Bit either(Bit a, Bit b) {
    if (a == One || b == One) return One;
    return a == Zero && b == Zero ? Zero : X;
}

Bit choose(Bit sel, Bit a, Bit b) {
    if (sel == One) return a;
    if (sel == Zero) return b;
    return a == b && a < Z ? a : X;
}

struct Word {
    std::uint64_t a = 0;
    std::uint64_t b = 0;

    Bit operator[](unsigned i) const { return Bit(((a >> i) & 1) | (((b >> i) & 1) << 1)); }
    void put(unsigned i, Bit v) {
        a |= std::uint64_t(v & 1) << i;
        b |= std::uint64_t(v >> 1) << i;
    }
    Word extended() const {
        Word result = *this;
        for (unsigned i = 2; i < 5; ++i) result.put(i, (*this)[1]);
        return result;
    }
    Bit all(unsigned width = 2) const {
        Bit v = One;
        for (unsigned i = 0; i < width; ++i) v = both(v, (*this)[i]);
        return v;
    }
    Bit any(unsigned width = 2) const {
        Bit v = Zero;
        for (unsigned i = 0; i < width; ++i) v = either(v, (*this)[i]);
        return v;
    }
};

void reductions(Word& out, unsigned shift, Word lanes, unsigned width = 8) {
    const Bit all = lanes.all(width);
    const Bit any = lanes.any(width);
    out.put(shift + 3, all);
    out.put(shift + 2, any);
    out.put(shift + 1, invert(all));
    out.put(shift, invert(any));
}

Word field(Bit high, Bit low, unsigned width, Word digits) {
    Word value;
    value.put(0, low);
    value.put(width - 1, high);
    for (unsigned i = 1; i + 1 < width; ++i) value.put(i, digits[(width + i) % 8]);
    return value;
}
} // namespace

int main() {
    GrhSIM_Tree dut;
    dut.init();
    bool wroteRoot = false, wroteMix = false, wrotePath = false;
    // Start with all 256 known inputs before any guarded model falls back.
    for (unsigned sample = 0; sample < 65536; ++sample) {
        const Word digits{sample & 255, sample >> 8};
        const auto input = [&](unsigned shift, auto& a, auto& b) {
            const Word value{(digits.a >> shift) & 3, (digits.b >> shift) & 3};
            a = value.a;
            b = value.b;
            return value;
        };
        const auto a = input(0, dut.a, dut.a__bval);
        const auto b = input(2, dut.b, dut.b__bval);
        const auto c = input(4, dut.c, dut.c__bval);
        const auto sel = input(6, dut.sel, dut.sel__bval);

        // Enumerate all four states independently for each decoder literal.
        constexpr unsigned positions[] = {3, 22, 5, 6, 7, 12, 13, 32};
        Word code, xTerms, zTerms, terms, replicas, decode;
        for (unsigned i = 0; i < 8; ++i) {
            const Bit v = digits[i];
            code.put(positions[i], v);
            const Bit literal = i < 2 ? v : invert(v);
            const Bit normalized = literal == Z ? X : literal;
            xTerms.put(7 - i, normalized);
            zTerms.put(7 - i, literal);
            terms.put(15 - i, normalized);
            terms.put(7 - i, literal);
        }
        // Vary the two edge digits without duplicating any one decoder input.
        const Bit high = Bit(digits[3] ^ digits[4]);
        const Bit low = Bit(digits[5] ^ digits[6]);
        code.put(40, high);
        code.put(0, low);
        dut.code = code.a;
        dut.code__bval = code.b;
        for (unsigned i = 0; i < 4; ++i) {
            replicas.put(12 + i, xTerms[6 + i % 2]);
            replicas.put(8 + i, zTerms[6 + i % 2]);
            replicas.put(4 + i, i % 2 ? (high == Z ? X : high) : invert(high));
            replicas.put(i, i % 2 ? low : invert(low));
        }
        reductions(decode, 8, xTerms);
        reductions(decode, 4, zTerms);
        decode.put(3, high < Z ? Zero : X);
        decode.put(2, high < Z ? One : X);
        decode.put(1, low < Z ? Zero : X);
        decode.put(0, low < Z ? One : X);

        // Each field contributes two independently enumerated edge bits.
        const Word nf = field(digits[0], digits[1], 3, digits);
        const Word lmul = field(digits[2], digits[3], 3, digits);
        const Word sew = field(digits[4], digits[5], 3, digits);
        const Word instr = field(digits[6], digits[7], 32, digits);
        dut.nf = nf.a;
        dut.nf__bval = nf.b;
        dut.lmul = lmul.a;
        dut.lmul__bval = lmul.b;
        dut.sew = sew.a;
        dut.sew__bval = sew.b;
        dut.instr = instr.a;
        dut.instr__bval = instr.b;
        Word mixed, repeated, opposed, fieldDecode;
        for (unsigned i = 0; i < 8; ++i)
            mixed.put(i, i % 2 ? invert(digits[i]) : digits[i]);
        constexpr unsigned repeatedBits[] = {0, 0, 3, 3, 4, 4, 7, 7};
        for (unsigned i = 0; i < 8; ++i) {
            const Bit v = mixed[repeatedBits[i]];
            repeated.put(i, v);
            opposed.put(i, i == 1 ? invert(v) : v);
        }
        reductions(fieldDecode, 8, mixed);
        reductions(fieldDecode, 4, repeated);
        reductions(fieldDecode, 0, opposed);

        Word wide, sparse, wideDecode;
        // Walk one 0, 1, Z or X through all positions on both known backgrounds.
        if (sample >= 256 && sample < 768) {
            const unsigned pattern = sample - 256;
            const Bit background = pattern & 64 ? One : Zero;
            for (unsigned i = 0; i < 64; ++i)
                wide.put(i, i == (pattern & 63) ? Bit(pattern >> 7) : background);
        } else {
            for (unsigned i = 0; i < 64; ++i) wide.put(i, digits[i % 8]);
        }
        dut.word64 = wide.a;
        dut.word64__bval = wide.b;
        constexpr unsigned selected[] = {63, 62, 37, 36, 3, 2, 1, 0};
        for (unsigned i = 0; i < 8; ++i) {
            const Bit v = wide[selected[i]];
            sparse.put(i, i % 2 ? invert(v) : v);
        }
        reductions(wideDecode, 4, sparse);
        reductions(wideDecode, 0, wide, 64);
        dut.clk = false;
        dut.eval();
        Word path, left, right, mix, root, branches, flags;
        for (unsigned i = 0; i < 2; ++i) {
            path.put(i, choose(sel.any(), a[i], b[i]));
            left.put(i, either(both(path[i], b[i]), both(invert(a[i]), c[i])));
            right.put(i, both(either(path[i], invert(b[i])), either(a[i], c[i])));
            mix.put(i, choose(sel[0], left[i], right[i]));
            root.put(i, either(both(invert(left[i]), right[i]), both(mix[i], path[i])));
            branches.put(6 + i, path[i]);
            branches.put(4 + i, left[i]);
            branches.put(2 + i, right[i]);
            branches.put(i, mix[i]);
        }
        flags.put(5, root.all());
        flags.put(4, root.any());
        flags.put(3, invert(left.all()));
        flags.put(2, invert(right.any()));
        flags.put(1, invert(path.any()));
        flags.put(0, mix.all());
        const auto check = [&](const char* name, unsigned aval, unsigned bval, Word expected) {
            if (aval == expected.a && bval == expected.b) return;
            std::fprintf(stderr, "sample %04x %s got %x/%x expected %" PRIx64 "/%" PRIx64 "\n",
                         sample, name, aval, bval, expected.a, expected.b);
            throw std::runtime_error("logic tree mismatch");
        };
        check("branches", dut.branches, dut.branches__bval, branches);
        check("result", dut.result, dut.result__bval, root);
        check("signed_path", dut.signed_path, dut.signed_path__bval, path.extended());
        check("signed_result", dut.signed_result, dut.signed_result__bval, root.extended());
        check("flags", dut.flags, dut.flags__bval, flags);
        check("terms", dut.terms, dut.terms__bval, terms);
        check("replicas", dut.replicas, dut.replicas__bval, replicas);
        check("decode", dut.decode, dut.decode__bval, decode);
        check("field_decode", dut.field_decode, dut.field_decode__bval, fieldDecode);
        check("wide_decode", dut.wide_decode, dut.wide_decode__bval, wideDecode);
        dut.clk = true;
        dut.eval();
        wroteRoot ^= root.any() == One;
        wroteMix ^= mix.all() == One;
        wrotePath ^= path.any() == One;
        check("wrote_root", dut.wrote_root, dut.wrote_root__bval, {wroteRoot, 0});
        check("wrote_mix", dut.wrote_mix, dut.wrote_mix__bval, {wroteMix, 0});
        check("wrote_path", dut.wrote_path, dut.wrote_path__bval, {wrotePath, 0});
    }
    std::puts("PASS 65536 four-state logic trees, 41-bit field and 64-bit word decoders, signed routing and write enables");
}
