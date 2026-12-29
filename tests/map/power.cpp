#include "grhsim_Power.hpp"

#include <array>
#include <cassert>
#include <cstdint>
#include <cstdio>

using Word = std::uint64_t;
static unsigned calls;
static std::uint32_t expected;

extern "C" std::int32_t power_read(std::int32_t index) {
    assert(std::uint32_t(index) == expected);
    return 1000 + ++calls;
}

struct Image {
    Word a, b;
    std::array<Word, 2> low, high, tail;
    std::uint32_t draw, implicitRow, explicitRow;
    bool operator==(const Image&) const = default;
};

template<class Model>
static void fallback(const Model& dut, bool expected) {
    if constexpr (requires { dut.using_fallback(); }) assert(dut.using_fallback() == expected);
}

static Image image(GrhSIM_Power& dut) {
    dut.eval();
    assert(!dut.a__bval && !dut.b__bval && dut.a != dut.b);
    assert(dut.fixed_value == 10 && dut.fixed_value__bval == 3);
    assert(dut.fill_x == 255 && dut.fill_x__bval == 255);
    assert(dut.fill_z == 0 && dut.fill_z__bval == 255);
    assert(!dut.explicit_draw__bval);
    Image result{dut.a, dut.b, {}, {}, {}, dut.explicit_draw, 0, 0};
    for (unsigned row = 0; row < 4; ++row) {
        dut.addr = row;
        dut.eval();
        assert(!dut.sample__bval);
        if (row == 0) result.implicitRow = dut.sample;
        if (row == 1) result.explicitRow = dut.sample;
        if (row == 2) {
            assert(dut.low == ~Word{1} && dut.high == ~Word{} && dut.tail == 3);
            assert(dut.low__bval == ~Word{} && dut.high__bval == ~Word{} && dut.tail__bval == 3);
            continue;
        }
        assert(!dut.low__bval && !dut.high__bval && !dut.tail__bval);
        if (row == 1) {
            assert(dut.tail == 1 && dut.high == 0x2345000000000000ULL && dut.low == 0x5678000000000000ULL);
            continue;
        }
        const auto i = row == 0 ? 0 : 1;
        result.low[i] = dut.low;
        result.high[i] = dut.high;
        result.tail[i] = dut.tail;
        assert(dut.low != dut.high && dut.tail <= 3);
    }
    assert(result.low[0] != result.low[1] && result.high[0] != result.high[1]);
    return result;
}

static Image run(GrhSIM_Power& dut, Word seed) {
    calls = 0;
    dut.init(seed);
    dut.data = 0x55;
    const auto initial = image(dut);
    expected = initial.a;
    for (unsigned i = 1; i <= 16; ++i) {
        dut.clk = true;
        dut.eval();
        dut.clk = false;
        dut.eval();
        assert(calls == i && dut.stamp == 1000 + i && !dut.stamp__bval);
    }
    fallback(dut, false);
    // A mask-only change introduces both X and Z and forces guarded replay.
    dut.data__bval = 3;
    const auto replayed = image(dut);
    assert(replayed == initial);
    fallback(dut, true);
    assert(calls == 16 && dut.stamp == 1016);
    dut.en = true;
    dut.clk = true;
    dut.eval();
    assert(calls == 17 && dut.stamp == 1017);
    assert(dut.a == 0x55 && dut.a__bval == 3 && dut.b == dut.a && dut.b__bval == 3);
    assert(dut.low == dut.a && dut.high == dut.a && dut.low__bval == 3 && dut.high__bval == 3);
    return initial;
}

int main() {
    GrhSIM_Power dut;
    dut.init();
    const auto defaults = image(dut);
    const auto seeded = run(dut, 1);
    assert(seeded == defaults);
    const auto first = run(dut, 0);
    const auto second = run(dut, Word{1} << 48);
    assert(first.a != second.a && first.b != second.b && first.low != second.low && first.high != second.high);
    assert(first.draw == second.draw && second.draw == defaults.draw);
    assert(first.implicitRow != second.implicitRow && first.explicitRow == second.explicitRow);
    const auto repeated = run(dut, 0);
    assert(first == repeated);
    std::puts("PASS seeded SV power-up, explicit initializers, partial wide RAM and late X/Z");
}
