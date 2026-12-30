#include "grhsim_Conditions.hpp"

#include <cassert>
#include <fstream>
#include <map>
#include <set>
#include <sstream>
#include <string>

int main() {
    GrhSIM_Conditions dut;
    dut.init();
    GrhSIM_Conditions::Debug debug(dut);
    for (unsigned bits : {0, 4, 6, 7}) {
        dut.a = bits >> 2;
        dut.b = (bits >> 1) & 1;
        dut.c = bits & 1;
        dut.x = bits;
        debug.eval();
        assert(dut.q == (bits == 6));
    }
    debug.write_coverage("conditions.dat");

    // Check the complete multiset, including unreachable patterns and
    // expressions sharing a line. Leading zeroes are significant.
    using Key = std::pair<unsigned, std::string>;
    std::multiset<std::pair<Key, unsigned>> actual, expected;
    std::map<std::pair<unsigned, unsigned>, unsigned> lines;
    unsigned continuous = 0;
    std::ifstream file("conditions.dat");
    std::string row;
    std::getline(file, row);
    while (std::getline(file, row)) {
        std::istringstream input(row);
        std::string fields[8];
        for (auto& field : fields) std::getline(input, field, '\t');
        const auto end = fields[2].rfind(':');
        const auto line = std::stoul(fields[2].substr(fields[2].rfind(':', end - 1) + 1));
        const auto hits = std::stoul(fields[7]);
        if (fields[1] == "line") {
            const auto column = std::stoul(fields[2].substr(end + 1));
            lines[{line, column}] += hits;
        } else if (fields[1] == "continuous") {
            ++continuous;
        } else {
            assert(fields[1] == "condition");
            actual.emplace(Key{line, fields[3]}, hits);
        }
    }
    assert(continuous == 10);
    // The folded initial block runs once. Unrolled loop copies share columns.
    const decltype(lines) expectedLines{
        {{13, 9}, 4}, {{14, 9}, 4}, {{14, 16}, 3},
        {{18, 19}, 1}, {{18, 32}, 1}, {{18, 39}, 0},
        {{20, 9}, 4}, {{21, 9}, 4}, {{21, 37}, 12}, {{21, 47}, 6},
        {{22, 9}, 4}, {{22, 16}, 2}};
    assert(lines == expectedLines);
    auto check = [&](unsigned line, const std::map<std::string, unsigned>& points) {
        for (const auto& [arm, hits] : points) expected.emplace(Key{line, arm}, hits);
    };
    check(2, {{"011", 0}, {"101", 0}, {"110", 1}, {"111", 1}});
    check(3, {{"000", 1}, {"001", 0}, {"010", 0}, {"100", 1}});
    check(4, {{"000", 1}, {"001", 0}, {"010", 0}, {"011", 0},
              {"100", 1}, {"101", 0}, {"110", 1}, {"111", 1}});
    check(5, {{"00", 1}, {"01", 0}, {"10", 1}});
    check(5, {{"01", 0}, {"10", 2}, {"11", 1}});
    check(6, {{"true", 3}, {"false", 1}});
    check(6, {{"01", 0}, {"10", 1}, {"11", 1}});
    check(6, {{"00", 1}, {"01", 0}, {"10", 0}});
    check(7, {{"0-", 1}, {"1-", 3}});
    check(9, {{"true", 1}, {"false", 3}});
    check(10, {{"01", 0}, {"10", 1}, {"11", 2}});
    check(14, {{"00", 1}, {"01", 0}, {"10", 1}, {"11", 1}});
    assert(actual == expected);
}
