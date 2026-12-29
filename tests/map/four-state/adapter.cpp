#include "grhsim_Alignment.hpp"
#include "svvm/model.hpp"

#include <memory>

namespace {
using namespace wolvrix::svvm;

constexpr ModelPort ports[] = {
    {"clk", 1, false}, {"rst", 1, false}, {"en", 1, false},
    {"addr", 2, false}, {"data", 4, false}, {"gate_sel", 1, false},
    {"result", 64, true}, {"choices", 8, true}, {"gates", 64, true}, {"gate_bits", 8, true},
    {"signed_reads", 8, true}, {"algebra", 32, true}, {"boundary", 64, true}, {"shifts", 64, true},
    {"matches_out", 25, true}
};

void* create() {
    auto dut = std::make_unique<GrhSIM_Alignment>();
    dut->init();
    return dut.release();
}

void evaluate(void* ptr, std::uint64_t* a, std::uint64_t* b) {
    auto& dut = *static_cast<GrhSIM_Alignment*>(ptr);
    dut.clk = a[0];
    dut.clk__bval = b[0];
    dut.rst = a[1];
    dut.rst__bval = b[1];
    dut.en = a[2];
    dut.en__bval = b[2];
    dut.addr = a[3];
    dut.addr__bval = b[3];
    dut.data = a[4];
    dut.data__bval = b[4];
    dut.gate_sel = a[5];
    dut.gate_sel__bval = b[5];
    dut.eval();
    a[6] = dut.result;
    b[6] = dut.result__bval;
    a[7] = dut.choices;
    b[7] = dut.choices__bval;
    a[8] = dut.gates;
    b[8] = dut.gates__bval;
    a[9] = dut.gate_bits;
    b[9] = dut.gate_bits__bval;
    a[10] = dut.signed_reads;
    b[10] = dut.signed_reads__bval;
    a[11] = dut.algebra;
    b[11] = dut.algebra__bval;
    a[12] = dut.boundary;
    b[12] = dut.boundary__bval;
    a[13] = dut.shifts;
    b[13] = dut.shifts__bval;
    a[14] = dut.matches_out;
    b[14] = dut.matches_out__bval;
}

constexpr ModelV2 model{{"tb_top.dut", ports, std::size(ports), create,
                         [](void* p) { delete static_cast<GrhSIM_Alignment*>(p); }, nullptr},
                        evaluate};
}

extern "C" const wolvrix::svvm::ModelV2* svvm_model_v2() {
    return &model;
}
