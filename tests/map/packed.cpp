#include "grhsim_Packed.hpp"

#include <cassert>
#include <cstdint>
#include <cstdio>

int main(int argc, char** argv) {
    assert(argc == 2);
    auto* file = std::fopen(argv[1], "w");
    assert(file);
    GrhSIM_Packed m;
    const auto sample = [&] {
        m.eval();
        for (std::uint64_t x : std::initializer_list<std::uint64_t>{
                 m.q1, m.q1__bval, m.q2, m.q2__bval, m.q4, m.q4__bval,
                 m.q8, m.q8__bval, m.q32, m.q32__bval, m.comb, m.comb__bval,
                 m.checks, m.checks__bval, m.masked, m.masked__bval, m.q33, m.q33__bval,
                 m.q63, m.q63__bval, m.q64, m.q64__bval, m.wide, m.wide__bval,
                 m.reductions, m.reductions__bval, m.total, m.total__bval,
                 m.difference, m.difference__bval, m.product, m.product__bval,
                 m.order, m.order__bval, m.sum32, m.sum32__bval, m.diff32, m.diff32__bval,
                 m.prod32, m.prod32__bval, m.order32, m.order32__bval,
                 m.row, m.row__bval, m.byte_row, m.byte_row__bval})
            std::fprintf(file, "%llx ", static_cast<unsigned long long>(x));
        std::fputc('\n', file);
    };
    for (std::uint64_t seed : {0ULL, 1ULL, 42ULL, ~0ULL}) {
        m.init(seed);
        m.clk = m.clk__bval = m.en = m.en__bval = m.last = m.last__bval = 0;
        m.d = m.d__bval = 0;
        sample();
        assert(m.q1__bval && m.q2__bval == 3 && m.q4__bval == 15);
        assert(m.q8 == 0xa5 && m.q8__bval == 0x66 && m.q32__bval == UINT32_MAX);
        assert(m.q33__bval == (UINT64_MAX >> 31) && m.q63__bval == (UINT64_MAX >> 1));
        assert(m.q64__bval == UINT64_MAX);
        assert(m.row__bval == UINT32_MAX && m.byte_row__bval == 255);
        m.randomize_initial_x();
        sample();
        assert(!m.q1__bval && !m.q2__bval && !m.q4__bval && !m.q32__bval);
        assert(!m.q33__bval && !m.q63__bval && !m.q64__bval);
        assert(!m.row__bval && !m.byte_row__bval);
        assert((m.q8 & 0xdb) == 0x81 && m.q8__bval == 0x42);
        for (unsigned n = 0; n < 4096; ++n) {
            m.clk = m.clk__bval = 0;
            sample();
            m.d = n * 0x9e3779b9u;
            m.d__bval = (n & 3u) ? n * 0x18619c63u : 0;
            m.en = n & 1;
            m.en__bval = (n >> 1) & 1;
            m.last = (n >> 2) & 1;
            m.last__bval = (n >> 3) & 1;
            m.clk = (n >> 4) & 1;
            m.clk__bval = (n >> 5) & 1;
            sample();
            m.clk = 1;
            m.clk__bval = 0;
            sample();
            m.randomize_initial_x();
            sample();
        }
    }
    assert(std::fclose(file) == 0);
    std::puts("PASS seeded 1/2/4/8/32/33/63/64-bit registers, masked writes, X/Z and edges");
}
