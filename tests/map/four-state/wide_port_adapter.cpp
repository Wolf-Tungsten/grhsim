#include "grhsim_WidePort.hpp"
#include "svvm/model.hpp"

#include <cstdlib>
#include <memory>

namespace {
using namespace wolvrix::svvm;
using Dut = GrhSIM_WidePort;
using Word = std::uint64_t;
constexpr ModelPort ports[] = {{"a", 130, false}, {"echo", 130, true}, {"clk", 1, false},
                               {"b", 128, false}, {"stored", 128, true}, {"s", 65, false},
                               {"mirror", 65, true}, {"tag", 1, true},
                               {"picks", 17, true}, {"patch", 16, true}, {"links", 16, true},
                               {"edit", 16, true}, {"reads", 24, true},
                               {"reverse_edit", 16, true}, {"signed_edit", 16, true},
                               {"wide_edit", 16, true}, {"saved", 1, true},
                               {"rows", 32, true}, {"fields", 16, true},
                               {"biased", 12, true}, {"patches", 64, true}};

void* create() {
    auto dut = std::make_unique<Dut>();
    dut->init();
    return dut.release();
}

void evaluate(void* ptr, Word* a, Word* b) {
    auto& dut = *static_cast<Dut*>(ptr);
    const auto drive = [](const Word* p, auto& src, auto& sign, auto& clk) {
        using Long = unsigned _BitInt(130);
        using SignedBits = unsigned _BitInt(65);
        src = p[0] | (Long(p[1]) << 64) | (Long(p[2]) << 128);
        clk = p[6];
        sign = p[11] | (SignedBits(p[12]) << 64);
    };
    drive(a, dut.a, dut.s, dut.clk);
    drive(b, dut.a__bval, dut.s__bval, dut.clk__bval);
    if (b[7] || b[8]) std::abort();
    dut.b = a[7] | (static_cast<unsigned _BitInt(128)>(a[8]) << 64);
    dut.eval();

    // Deliberately set unused bits in the last word of each partial port.
    const auto read = [](Word* p, const auto& echo, const auto& stored, const auto& mirror,
                         Word tag, Word picks, Word patch) {
        p[3] = Word(echo);
        p[4] = Word(echo >> 64);
        p[5] = Word(echo >> 128) | ~Word(3);
        p[9] = Word(stored);
        p[10] = Word(stored >> 64);
        p[13] = Word(mirror);
        p[14] = Word(mirror >> 64) | ~Word(1);
        p[15] = tag;
        p[16] = picks;
        p[17] = patch;
    };
    read(a, dut.echo, dut.stored, dut.mirror, dut.tag, dut.picks, dut.patch);
    read(b, dut.echo__bval, dut.stored__bval, dut.mirror__bval, dut.tag__bval,
         dut.picks__bval, dut.patch__bval);
    a[18] = dut.links;
    b[18] = dut.links__bval;
    a[19] = dut.edit;
    b[19] = dut.edit__bval;
    a[20] = dut.reads;
    b[20] = dut.reads__bval;
    a[21] = dut.reverse_edit;
    b[21] = dut.reverse_edit__bval;
    a[22] = dut.signed_edit;
    b[22] = dut.signed_edit__bval;
    a[23] = dut.wide_edit;
    b[23] = dut.wide_edit__bval;
    a[24] = dut.saved;
    b[24] = dut.saved__bval;
    a[25] = dut.rows;
    b[25] = dut.rows__bval;
    a[26] = dut.fields;
    b[26] = dut.fields__bval;
    a[27] = dut.biased;
    b[27] = dut.biased__bval;
    a[28] = dut.patches;
    b[28] = dut.patches__bval;
}

constexpr ModelV2 model{{"wide_port_tb.dut", ports, std::size(ports), create,
                         [](void* p) { delete static_cast<Dut*>(p); }, nullptr}, evaluate};
}

extern "C" const wolvrix::svvm::ModelV2* svvm_model_v2() {
    return &model;
}
