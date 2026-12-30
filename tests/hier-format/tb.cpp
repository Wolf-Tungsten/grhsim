#include "grhsim_HierFormat.hpp"

#include <iostream>
#include <memory>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>

static std::set<std::string> runOnce(const char* scope, bool sel) {
    std::ostringstream out;
    auto* old = std::cout.rdbuf(out.rdbuf());
    GrhSIM_HierFormat::RuntimeOptions opt;
    if (scope) opt.instancePath = scope;
    auto m = scope ? std::make_unique<GrhSIM_HierFormat>(opt) : std::make_unique<GrhSIM_HierFormat>();
    m->init();
    m->clk = 0; m->en = 1; m->sel = sel; m->x = 7; m->eval();
    m->clk = 1; m->eval();
    std::cout.rdbuf(old);
    std::set<std::string> lines;
    std::istringstream in(out.str());
    for (std::string line; std::getline(in, line);) lines.insert(line);
    return lines;
}

int main() {
    for (const char* root : {static_cast<const char*>(nullptr), "harness.dut"}) {
        for (const bool sel : {false, true}) {
            const std::string p = root ? root : "HierFormat";
            std::set<std::string> expected{"TOP:" + p, "PLAIN:7"};
            for (const std::string sub : {"u_mid.u_arr[0]", "u_mid.u_arr[1]", "u_mid.g_mid[0].u_sub", "u_mid.g_mid[1].u_sub"}) {
                const std::string full = p + "." + sub;
                expected.insert("LEAF:" + full + " d=7");
                expected.insert("SF:" + full + ":7");
                expected.insert((sel ? "DYN1:" : "DYN0:") + full);
                expected.insert("STROBE:" + full);
                expected.insert("GEN:" + full + ".g_leaf[0]:0");
                expected.insert("GEN:" + full + ".g_leaf[1]:1");
            }
            if (runOnce(root, sel) != expected)
                throw std::runtime_error("SV hierarchical format mismatch for " + p);
        }
    }
}
