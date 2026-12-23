#include "grhsim_ParamTop.hpp"
#include "grhsim_SvTop.hpp"

#include <cassert>

int main() {
    GrhSIM_ParamTop add;
    add.init();
    GrhSIM_ParamTop::Debug debug(add);
    for (unsigned a = 0; a < 256; ++a) {
        for (unsigned b = 0; b < 256; ++b) {
            add.a = a;
            add.b = b;
            debug.eval();
            assert(add.y == ((a + b) & 0xff));
        }
    }

    GrhSIM_SvTop invert;
    invert.init();
    for (unsigned data = 0; data < 256; ++data) {
        invert.data = data;
        invert.eval();
        assert(invert.out == (data ^ 0xff));
    }
}
