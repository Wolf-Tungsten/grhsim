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
        invert.clock = false;
        unsigned _BitInt(72) expected = 0;
        for (unsigned lane = 0; lane < 8; ++lane) {
            const unsigned value = (data + lane * 79) & 511;
            invert.wide_lanes[lane] = value;
            if (lane < 4) invert.narrow_lanes[lane] = value;
            expected |= static_cast<unsigned _BitInt(72)>(value) << (9 * lane);
        }
        invert.eval();
        invert.clock = true;
        invert.eval();
        assert(invert.out == (data ^ 0xff));
        assert(invert.narrow == (expected & 0xfffffffffULL));
        assert(invert.wide == expected);
    }
}
