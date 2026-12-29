#include "grhsim_Host.hpp"
#include <cassert>
static int count;
extern "C" void sampled(std::int32_t data) {
    assert(data == 0x51);
    ++count;
}
int main() {
    GrhSIM_Host h;
    h.init();
    h.data = 0xf3;
    h.data__bval = 0xa6;
    h.eval();
    assert(count == 0);
    h.clock__bval = true;
    h.eval();
    assert(count == 1);
    h.clock = true;
    h.eval();
    assert(count == 1);
    h.clock__bval = false;
    h.eval();
    assert(count == 2);
    h.clock = false;
    h.eval();
    h.clock = true;
    h.eval();
    assert(count == 3);
}
