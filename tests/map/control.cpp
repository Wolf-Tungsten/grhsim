#include "grhsim_Control.hpp"

#include <cstdio>

int main() {
    GrhSIM_Control dut;
    dut.init();
    dut.rst_n = true;
    dut.value = 10;
    dut.eval();
    dut.rst_n = false;
    dut.eval();
    if (dut.counted || dut.counted__bval) return 1;
    dut.rst_n = true;
    dut.en__bval = true;
    dut.clk = true;
    dut.eval();
    std::printf("proc %u/%u cond %u/%u switched %u/%u counted %u/%u gated %u/%u latched %u/%u\n",
                dut.proc, dut.proc__bval, dut.cond, dut.cond__bval, dut.switched, dut.switched__bval,
                dut.counted, dut.counted__bval, dut.gated, dut.gated__bval, dut.latched, dut.latched__bval);
    if (dut.proc != 5 || dut.proc__bval || dut.cond != 15 || dut.cond__bval != 15) return 2;
    if (dut.switched != 2 || dut.switched__bval || dut.counted != 1 || dut.counted__bval) return 3;
    if (dut.gated != 1 || dut.gated__bval || dut.latched__bval != 15) return 4;
    dut.en__bval = false;
    dut.en = true;
    dut.eval();
    if (dut.gated != 2 || dut.latched != 10 || dut.latched__bval) return 5;
    dut.value__bval = 12;
    dut.eval();
    if (dut.extended != 250 || dut.extended__bval != 252 || dut.rotated != 10 || dut.rotated__bval != 3)
        return 6;
    std::puts("PASS control");
}
