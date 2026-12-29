#include "grhsim_NbaPass.hpp"
#include "svvm/model.hpp"

#include <memory>

namespace {
using namespace wolvrix::svvm;
using Dut = GrhSIM_NbaPass;
constexpr ModelPort ports[] = {{"d", 4, false}, {"q", 4, true},
                               {"clk", 1, false}, {"registered", 4, true},
                               {"direct", 4, true}, {"stored", 4, true}};

void* create() {
    auto dut = std::make_unique<Dut>();
    dut->init();
    return dut.release();
}

void evaluate(void* ptr, std::uint64_t* a, std::uint64_t* b) {
    auto& dut = *static_cast<Dut*>(ptr);
    dut.d = a[0];
    dut.d__bval = b[0];
    dut.clk = a[2];
    dut.clk__bval = b[2];
    dut.eval();
    a[1] = dut.q;
    b[1] = dut.q__bval;
    a[3] = dut.registered;
    b[3] = dut.registered__bval;
    a[4] = dut.direct;
    b[4] = dut.direct__bval;
    a[5] = dut.stored;
    b[5] = dut.stored__bval;
}

#ifndef DUT_PATH
#define DUT_PATH "nba_tb.dut"
#endif
constexpr ModelV2 model{{DUT_PATH, ports, std::size(ports), create,
                         [](void* p) { delete static_cast<Dut*>(p); }, nullptr}, evaluate};
}

extern "C" const wolvrix::svvm::ModelV2* svvm_model_v2() {
    return &model;
}
