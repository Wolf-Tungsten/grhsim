#include "grhsim_Mem.hpp"

#include <array>
#include <cassert>
#include <cstdint>
#include <cstdio>

struct Image {
    std::array<std::uint8_t, 16> rows;
    std::uint8_t q;
    std::uint64_t live;
    std::uint64_t tiedRandom;
    bool operator==(const Image&) const = default;
};

static Image run(GrhSIM_Mem& m, std::uint64_t seed) {
    m.init(seed);
    m.eval();
    // Only Quiet has a disabled write in every instance.
    assert(!m.disabled && !m.disabled__bval && !m.live__bval && !m.tiedRandom__bval);
    Image image{{}, m.q, m.live, m.tiedRandom};
    for (unsigned i = 0; i < 16; ++i) {
        m.address = i * 1092;
        m.eval();
        assert(!m.result__bval && !m.q__bval);
        image.rows[i] = m.result;
    }
    m.address__bval = 1;
    m.eval();
    assert(m.result == 255 && m.result__bval == 255);
    m.address__bval = 0;
    for (unsigned i = 0; i < 16; ++i) {
        m.address = i * 1092;
        m.eval();
        assert(m.result == image.rows[i] && !m.result__bval && m.q == image.q && !m.q__bval);
    }
    m.reset = true;
    m.eval();
    assert(m.q == 17 && !m.q__bval && m.result == image.rows[15] && !m.result__bval);
    assert(!m.disabled && !m.disabled__bval && m.live == image.live && !m.live__bval);
    assert(m.tiedRandom == image.tiedRandom && !m.tiedRandom__bval);
    m.reset = false;
    m.data = 0xab;
    m.data__bval = 0x3c;
    m.enable = true;
    m.clock = true;
    m.eval();
    assert(m.q == m.data && m.result == m.data);
    assert(m.q__bval == m.data__bval && m.result__bval == m.data__bval);
    assert(!m.disabled && !m.disabled__bval);
    assert(m.live == m.data && m.live__bval == m.data__bval);
    assert(m.tiedRandom == image.tiedRandom && !m.tiedRandom__bval);
    return image;
}

int main() {
    GrhSIM_Mem m;
    const auto first = run(m, 0);
    const auto second = run(m, UINT64_MAX);
    const auto repeated = run(m, 0);
    assert(first == repeated && first.live != second.live);
    assert(first.tiedRandom != second.tiedRandom);
    bool variedRows = false, variedSeeds = false;
    for (unsigned i = 0; i < 16; ++i) {
        variedRows |= first.rows[i] != first.rows[0];
        variedSeeds |= first.rows[i] != second.rows[i];
    }
    assert(variedRows && variedSeeds);
    std::puts("PASS FIRRTL tied and live register enables, seeded memory, async reset and runtime X/Z");
}
