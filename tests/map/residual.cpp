#include "grhsim_Mem.hpp"

#include <array>
#include <cassert>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

using Snapshot = std::vector<unsigned char>;

static Snapshot save(const GrhSIM_Mem& m) {
    Snapshot bytes;
    m.save_snapshot([&](void* data, std::size_t n) {
        const auto* p = static_cast<unsigned char*>(data);
        bytes.insert(bytes.end(), p, p + n);
    });
    return bytes;
}

static void restore(GrhSIM_Mem& m, const Snapshot& bytes) {
    std::size_t pos = 0;
    m.load_snapshot([&](void* data, std::size_t n) {
        assert(n <= bytes.size() - pos);
        std::memcpy(data, bytes.data() + pos, n);
        pos += n;
    });
    assert(pos == bytes.size());
}

static auto run(GrhSIM_Mem& m, std::uint64_t seed) {
    m.init(seed);
    m.clock = m.reset = m.enable = false;
    m.address = 3;
    m.eval();
    assert(m.q__bval == 255 && m.result__bval == 255 && m.live__bval == UINT64_MAX);
    assert(m.tiedRandom__bval == UINT64_MAX);
    assert(!m.disabled && !m.disabled__bval);
    // Drive a time-zero edge. Only the X bits of the resulting storage
    // may change, including in the addressed RAM row.
    m.data = 0xac;
    m.data__bval = 0x3c;
    m.clock = m.enable = true;
    m.eval();
    assert(m.q == 0xac && m.result == 0xac && m.q__bval == 0x3c && m.result__bval == 0x3c);
    m.randomize_initial_x();
    m.eval();
    assert((m.q & 0xd3) == 0x80 && (m.result & 0xd3) == 0x80);
    assert(m.q__bval == 0x10 && m.result__bval == 0x10 && m.live__bval == 0x10);
    assert(!m.tiedRandom__bval);
    assert(!m.disabled && !m.disabled__bval);
    std::array<std::uint8_t, 16> image{};
    for (unsigned i = 0; i < image.size(); ++i) {
        m.address = i * 1000;
        m.eval();
        assert(!m.result__bval);
        image[i] = m.result;
    }
    m.clock = false;
    m.eval();
    m.clock = true;
    m.eval();
    m.randomize_initial_x();
    m.eval();
    assert(m.q == 0xac && m.result == 0xac && m.q__bval == 0x3c && m.result__bval == 0x3c);
    return image;
}

static void checkSnapshot() {
    GrhSIM_Mem m;
    m.init(17);
    m.eval();
    const auto pending = save(m);
    m.randomize_initial_x();
    m.eval();
    const auto expected = m.live;
    assert(!m.live__bval);
    m.init(99);
    m.eval();
    m.randomize_initial_x();
    m.eval();
    assert(m.live != expected);
    restore(m, pending);
    m.randomize_initial_x();
    m.eval();
    assert(!m.live__bval && m.live == expected);

    m.clock = m.enable = true;
    m.data = m.data__bval = 255;
    m.eval();
    assert(m.q__bval == 255);
    const auto filled = save(m);
    m.init(99);
    restore(m, filled);
    m.randomize_initial_x();
    m.eval();
    assert(m.q == 255 && m.q__bval == 255);
}

int main() {
    checkSnapshot();
    GrhSIM_Mem m;
    const auto first = run(m, 0);
    assert(first != run(m, UINT64_MAX));
    assert(first == run(m, 0));
    std::puts("PASS FIRRTL end-of-time-zero RAM and registers, one-shot fill, runtime X/Z and reseed");
}
