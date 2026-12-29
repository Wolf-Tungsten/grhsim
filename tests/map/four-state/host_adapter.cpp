#include "grhsim_LogicHost.hpp"
#include "svvm/model.hpp"

#include <memory>

namespace {
using namespace wolvrix::svvm;
using Dut = GrhSIM_LogicHost;
constexpr ModelPort ports[] = {{"clk", 1, false}, {"data", 64, false}, {"low", 64, true},
                               {"high", 64, true}, {"flags", 3, true}, {"extra", 64, true}};
void* create() {
    auto dut = std::make_unique<Dut>();
    dut->init();
    return dut.release();
}

void evaluate(void* ptr, std::uint64_t* a, std::uint64_t* b) {
    auto& dut = *static_cast<Dut*>(ptr);
    dut.clk = a[0];
    dut.clk__bval = b[0];
    dut.data = a[1];
    dut.data__bval = b[1];
    dut.eval();
    a[2] = dut.low;
    b[2] = dut.low__bval;
    a[3] = dut.high;
    b[3] = dut.high__bval;
    a[4] = dut.flags;
    b[4] = dut.flags__bval;
    a[5] = dut.extra;
    b[5] = dut.extra__bval;
}

constexpr ModelV2 model{{"logic_host_tb.dut", ports, std::size(ports), create,
                         [](void* p) { delete static_cast<Dut*>(p); }, nullptr}, evaluate};
}

extern "C" const wolvrix::svvm::ModelV2* svvm_model_v2() {
    return &model;
}
