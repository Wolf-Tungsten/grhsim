#include "grhsim_CoverageProbe.hpp"

#include <cassert>
#include <fstream>
#include <map>
#include <sstream>
#include <string>

int main() {
    GrhSIM_CoverageProbe dut;
    dut.init();
    GrhSIM_CoverageProbe::Debug debug(dut);
    auto sample = [&](bool a, bool b) {
        dut.a = a;
        dut.b = b;
        debug.eval();
        assert(dut.q == (a && b));
    };
    sample(false, false);
    sample(true, true);
    debug.reset_coverage();
    sample(false, false);
    sample(true, false);
    sample(true, true);
    debug.configure_coverage(false);
    sample(false, false);
    debug.configure_coverage(true);
    sample(false, false);
    sample(false, true);
    debug.write_coverage("coverage.dat");

    std::ifstream file("coverage.dat");
    std::string row;
    std::getline(file, row);
    std::map<std::string, unsigned> toggles;
    std::map<std::string, unsigned> conditions;
    while (std::getline(file, row)) {
        std::istringstream input(row);
        std::string fields[8];
        for (auto& f : fields) std::getline(input, f, '\t');
        if (fields[1] == "toggle") toggles.emplace(fields[3], std::stoul(fields[7]));
        else {
            assert(fields[1] == "condition");
            const auto inserted = conditions.emplace(fields[3], std::stoul(fields[7]));
            assert(inserted.second);
        }
    }
    // Only two samples reach the mux. The final 01 is outside the when.
    const std::map<std::string, unsigned> expected{
        {"true", 1}, {"false", 1}, {"01", 0}, {"10", 1}, {"11", 1}};
    assert(conditions == expected);
    assert(toggles.size() == 6);
    for (std::string name : {"a", "b", "q"}) {
        assert(toggles.at(name + "[0]:0->1") == (name == "b" ? 2 : 1));
        assert(toggles.at(name + "[0]:1->0") == 0);
    }
}
