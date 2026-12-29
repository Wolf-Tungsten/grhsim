#include "grhsim_Shape.hpp"
#include <cassert>

int main() {
    GrhSIM_Shape m;
    m.init();
    m.x = {0x83, 0x0f};
    m.y = {0x8f, 0xf0};
    m.single = {1};
    m.other = {0};
    m.sel__bval = true;
    m.eval();
    assert(m.result == 0x8f && m.result__bval == 0x0c);
    assert(m.selected && m.selected__bval);
    m.idx = true;
    m.eval();
    assert(m.result == 0xff && m.result__bval == 0xff);
    m.sel__bval = false;
    m.sel = true;
    m.eval();
    assert(m.result == 0x0f && m.result__bval == 0);
    assert(m.selected && !m.selected__bval);
}
