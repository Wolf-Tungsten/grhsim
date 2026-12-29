#include "grhsim_PowerAlignment.hpp"
#include "svvm/model.hpp"

#include <memory>

namespace {
using namespace wolvrix::svvm;
using Dut = GrhSIM_PowerAlignment;
constexpr ModelPort ports[] = {
    {"clk", 1, false}, {"addr", 2, false}, {"data", 32, false},
    {"words", 64, true}, {"row_lo", 64, true}, {"row_hi", 64, true},
    {"wide_lo", 64, true}, {"wide_hi", 64, true}, {"row_top", 2, true},
    {"wide_top", 2, true}, {"fixed_values", 32, true}, {"nets", 24, true}
};

void* create() {
    auto dut = std::make_unique<Dut>();
    dut->init(1);
    return dut.release();
}

void evaluate(void* ptr, std::uint64_t* a, std::uint64_t* b) {
    auto& dut = *static_cast<Dut*>(ptr);
    dut.clk = a[0];
    dut.clk__bval = b[0];
    dut.addr = a[1];
    dut.addr__bval = b[1];
    dut.data = a[2];
    dut.data__bval = b[2];
    dut.eval();
    a[3] = dut.words;
    b[3] = dut.words__bval;
    a[4] = dut.row_lo;
    b[4] = dut.row_lo__bval;
    a[5] = dut.row_hi;
    b[5] = dut.row_hi__bval;
    a[6] = dut.wide_lo;
    b[6] = dut.wide_lo__bval;
    a[7] = dut.wide_hi;
    b[7] = dut.wide_hi__bval;
    a[8] = dut.row_top;
    b[8] = dut.row_top__bval;
    a[9] = dut.wide_top;
    b[9] = dut.wide_top__bval;
    a[10] = dut.fixed_values;
    b[10] = dut.fixed_values__bval;
    a[11] = dut.nets;
    b[11] = dut.nets__bval;
}

constexpr ModelV2 model{{"power_tb.dut", ports, std::size(ports), create,
                         [](void* p) { delete static_cast<Dut*>(p); }, nullptr}, evaluate};
}

extern "C" const wolvrix::svvm::ModelV2* svvm_model_v2() {
    return &model;
}

#ifdef POWER_RESIDUAL_X
extern "C" void svvm_model_randomize_initial_x(void* ptr) {
    static_cast<Dut*>(ptr)->randomize_initial_x();
}
#endif
