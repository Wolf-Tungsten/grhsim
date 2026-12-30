#include "grhsim_ArgBits.hpp"

#include <cassert>

int main() {
    GrhSIM_ArgBits::RuntimeOptions options;
    options.plusargs = {"+bits=ab", "+optional=37"};
    GrhSIM_ArgBits configured(options);
    configured.init();
    for (bool unknown : {false, true}) {
        configured.trigger__bval = unknown;
        configured.eval();
        assert(configured.observed__bval == unknown);
        assert(configured.bits == 0xab && configured.bits__bval == 0);
        assert(configured.optionalValue == 37 && configured.optionalValue__bval == 0);
        assert(configured.present && !configured.present__bval);
    }
    GrhSIM_ArgBits absent;
    absent.init();
    absent.eval();
    assert(absent.bits == 0xa5 && absent.bits__bval == 0x30);
    assert(absent.optionalValue__bval == 0xff);
    assert(!absent.present && !absent.present__bval);
}
