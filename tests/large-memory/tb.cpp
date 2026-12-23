#include "grhsim_Ram.hpp"

#include <cassert>
#include <cstdint>
#include <cstring>
#include <vector>

int main() {
    constexpr std::size_t depth = 1ULL << 28;
    constexpr std::uint64_t pattern = 0xdeadbeef12345678ULL;
    GrhSIM_Ram dut;
    dut.init();
    auto read = [&](std::uint32_t addr) {
        dut.clock = false;
        dut.wen = false;
        dut.addr = addr;
        dut.eval();
        return dut.out;
    };
    auto write = [&](std::uint32_t addr, std::uint64_t value) {
        dut.addr = addr;
        dut.data = value;
        dut.wen = true;
        dut.clock = false;
        dut.eval();
        dut.clock = true;
        dut.eval();
    };
    // Cross the old signed and unsigned 32-bit bit-offset boundaries.
    constexpr std::uint32_t rows[]{0, (1U << 25) - 1, 1U << 25, 1U << 26, depth - 1};
    for (auto i : rows) {
        assert(read(i) == 0);
        write(i, pattern + i);
    }
    for (auto i : rows) assert(read(i) == pattern + i);
#ifdef TEST_ACCESS
    using Status = GrhSIM_Ram::BackdoorStatus;
    {
        std::vector<std::uint64_t> words(depth);
        assert(dut.backdoor_read_logic(0, words) == Status::ok);
        for (auto i : rows) assert(words[i] == pattern + i);
        words.back() = pattern;
        assert(dut.backdoor_write_logic(0, words) == Status::ok);
        assert(read(depth - 1) == pattern);
    }
    std::vector<std::uint8_t> image;
    image.reserve(depth * sizeof(std::uint64_t) + 4096);
    dut.save_snapshot([&](void* data, std::size_t size) {
        const auto first = static_cast<const std::uint8_t*>(data);
        image.insert(image.end(), first, first + size);
    });
    assert(image.size() > depth * sizeof(std::uint64_t));
    dut.init();
    assert(read(depth - 1) == 0);
    std::size_t offset = 0;
    dut.load_snapshot([&](void* data, std::size_t size) {
        assert(size <= image.size() - offset);
        std::memcpy(data, image.data() + offset, size);
        offset += size;
    });
    assert(offset == image.size());
    assert(read(depth - 1) == pattern);
    assert(read(1U << 26) == pattern + (1U << 26));
#endif
}
