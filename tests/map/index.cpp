#include "grhsim_Index.hpp"

#include <cstdint>
#include <iostream>

int main() {
    GrhSIM_Index dut;
    dut.init();
    std::uint32_t data = 0xffff, unknown = 0xffff;
    std::uint32_t lanes = 0xffff, laneMask = 0xffff;
    for (unsigned i = 0; i < 1024; ++i) {
        dut.clk = false;
        dut.a = dut.d = 0xabc5u * (i + 1);
        dut.a__bval = dut.d__bval = i % 3 ? 0xbe91u * i : 0;
        dut.probe = i & 15;
        dut.probe__bval = (i >> 4) & 15;
        dut.lane = i & 3;
        dut.eval();
        const auto lane = dut.lane;
        const auto read = [&](unsigned x, unsigned tap, unsigned picks, unsigned bit) {
            const auto part = (x >> (12 - lane)) & 15;
            return tap == (((x >> 15) << 4) | ((x >> 7) & 15)) &&
                   picks == (part * 17) && bit == ((x >> (15 - lane)) & 1);
        };
        if (!read(dut.a, dut.tap, dut.picks, dut.narrow) ||
            !read(dut.a__bval, dut.tap__bval, dut.picks__bval, dut.narrow__bval)) {
            std::cerr << "packed read mismatch at " << i << '\n';
            return 1;
        }
        dut.clk = true;
        dut.eval();
        const auto write = [&](unsigned old, unsigned x, unsigned probe) {
            const unsigned shift = 3 - lane;
            return ((x & 1) << 15) | ((x & 15) << 11) | (x & 0x780) |
                   (old & 0x7f & ~(15u << shift)) | (probe << shift);
        };
        data = write(data, dut.a, dut.probe);
        unknown = write(unknown, dut.a__bval, dut.probe__bval);
        const auto update = [&](unsigned old, unsigned x, unsigned probe) {
            // Lane zero is outside [1:4]. A later write to lane 3 wins.
            if (lane) {
                const unsigned shift = 4 * (3 - lane);
                const unsigned byte = ((x >> 5) & 0xf0) | probe;
                old = (old & ~(0xffu << shift)) | (byte << shift);
            }
            return (old & ~0xf0u) | ((x >> 8) & 0xf0);
        };
        lanes = update(lanes, dut.a, dut.probe);
        laneMask = update(laneMask, dut.a__bval, dut.probe__bval);
        if (dut.vector != lanes || dut.vector__bval != laneMask ||
            dut.element != ((lanes >> (4 * (3 - lane))) & 15) ||
            dut.element__bval != ((laneMask >> (4 * (3 - lane))) & 15)) {
            std::cerr << "mixed packed lane write mismatch at " << i << '\n';
            return 1;
        }
        if (dut.saved != data || dut.mirror != data ||
            dut.saved__bval != unknown || dut.mirror__bval != unknown) {
            std::cerr << "packed write mismatch at " << i << " expected " << data << "/" << unknown
                      << " got " << dut.saved << "/" << dut.saved__bval << " and "
                      << dut.mirror << "/" << dut.mirror__bval << '\n';
            return 1;
        }
    }
    std::cout << "PASS ascending and descending packed reads, connections and partial writes\n";
}
