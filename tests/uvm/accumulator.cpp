#include "grhsim_Accumulator.hpp"
#include "svvm/edge_vm.hpp"

#include <array>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <stdexcept>
#include <vector>

using namespace wolvrix::svvm;

int main(int argc, char** argv) {
    try {
        if (argc != 2 && argc != 3)
            throw std::runtime_error("expected testbench file");
        std::ifstream input(argv[1]);
        if (!input)
            throw std::runtime_error("cannot open testbench");
        const std::string source(std::istreambuf_iterator<char>{input}, {});
        const Port ports[] = {{"clock", Direction::Clock, 1}, {"total", Direction::Sample, 8},
                              {"reset", Direction::Drive, 1}, {"data", Direction::Drive, 8},
                              {"mismatch", Direction::Drive, 1}};
        std::vector<std::filesystem::path> packages;
        if (argc == 3)
            packages.emplace_back(argv[2]);
        EdgeVm vm(source, argv[1], ports, packages);
        GrhSIM_Accumulator dut;
        dut.init();
        std::array<std::uint64_t, std::size(ports)> values{};
        auto& [clock, total, reset, data, mismatch] = values;
        bool done = vm.resume(Event::Start, values);
        for (unsigned cycle = 0; cycle < 4; ++cycle) {
            if (done)
                throw std::runtime_error("testbench stopped early");
            dut.clock = false;
            dut.reset = reset;
            dut.data = data;
            dut.eval();
            // Snapshot before the rising edge. The VM may only sample here.
            total = dut.total;
            clock = 1;
            vm.resume(Event::Rising, values);
            dut.clock = true;
            dut.eval();
            std::printf("reset=%d data=%u total=%u\n", int(reset), unsigned(data), unsigned(dut.total));
            // Present the settled value before staging the next low-phase drives.
            total = dut.total;
            clock = 0;
            done = vm.resume(Event::Falling, values);
            if (mismatch)
                throw std::runtime_error("SV monitor mismatch at cycle " + std::to_string(cycle + 1));
        }
        if (!done)
            throw std::runtime_error("testbench timed out");
        return 0;
    } catch (const std::exception& e) {
        std::fprintf(stderr, "%s\n", e.what());
        return 1;
    }
}
