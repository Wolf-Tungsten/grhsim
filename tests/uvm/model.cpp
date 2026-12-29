#include "grhsim_Accumulator.hpp"
#include "svvm/model.hpp"

#include <memory>

namespace {
using namespace wolvrix::svvm;
constexpr ModelPort ports[] = {
    {"clock", 1, false}, {"reset", 1, false}, {"data", 8, false}, {"total", 8, true}
};

void* create() {
    auto model = std::make_unique<GrhSIM_Accumulator>();
    model->init();
    return model.release();
}

void evaluate(void* instance, std::uint64_t* values) {
    auto& dut = *static_cast<GrhSIM_Accumulator*>(instance);
    dut.clock = values[0];
    dut.reset = values[1];
    dut.data = values[2];
    dut.eval();
    values[3] = dut.total;
}

constexpr Model model{"Accumulator", ports, std::size(ports), create,
                      [](void* instance) { delete static_cast<GrhSIM_Accumulator*>(instance); },
                      evaluate};
} // namespace

extern "C" const wolvrix::svvm::Model* svvm_model_v1() {
    return &model;
}
