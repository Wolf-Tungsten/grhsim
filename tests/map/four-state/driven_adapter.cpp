#include "grhsim_Driven.hpp"
#include "svvm/model.hpp"

#include <cstdio>
#include <memory>

namespace {
using namespace wolvrix::svvm;
using Dut = GrhSIM_Driven;
constexpr ModelPort ports[] = {
    {"update", 1, false}, {"slice", 8, true}, {"ascending", 8, true}, {"row", 8, true},
    {"nested", 8, true}, {"direct", 8, true}, {"indirect", 8, true}, {"complete", 8, true},
    {"whole_range", 8, true}, {"packed_row", 8, true}
};

void* create() {
    auto dut = std::make_unique<Dut>();
    dut->init();
    return dut.release();
}

void evaluate(void* ptr, std::uint64_t* a, std::uint64_t* b) {
    auto& dut = *static_cast<Dut*>(ptr);
    dut.update = a[0];
    dut.update__bval = b[0];
    dut.eval();
    std::puts(dut.update ? "DRIVEN eval 1" : "DRIVEN eval 0");
    a[1] = dut.slice;
    b[1] = dut.slice__bval;
    a[2] = dut.ascending;
    b[2] = dut.ascending__bval;
    a[3] = dut.row;
    b[3] = dut.row__bval;
    a[4] = dut.nested;
    b[4] = dut.nested__bval;
    a[5] = dut.direct;
    b[5] = dut.direct__bval;
    a[6] = dut.indirect;
    b[6] = dut.indirect__bval;
    a[7] = dut.complete;
    b[7] = dut.complete__bval;
    a[8] = dut.whole_range;
    b[8] = dut.whole_range__bval;
    a[9] = dut.packed_row;
    b[9] = dut.packed_row__bval;
}

constexpr ModelV2 model{{"driven_tb.wrapper.dut", ports, std::size(ports), create,
                         [](void* p) { delete static_cast<Dut*>(p); }, nullptr}, evaluate};
}

extern "C" const wolvrix::svvm::ModelV2* svvm_model_v2() {
    return &model;
}

#ifdef DRIVEN_HOOK
extern "C" void svvm_model_randomize_initial_x(void* ptr) {
    static_cast<Dut*>(ptr)->randomize_initial_x();
    std::puts("DRIVEN init");
}
#endif
