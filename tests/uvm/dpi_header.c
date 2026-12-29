#include <svdpi.h>

#include <assert.h>
#include <stddef.h>

int main(void) {
    svBitVecVal bits[SV_PACKED_DATA_NELEMS(65)] = {0};
    svLogicVecVal logic[SV_PACKED_DATA_NELEMS(65)] = {{0, 0}};
    assert(sizeof(svBit) == 1 && sizeof(svLogic) == 1);
    assert(sizeof(bits) == 12 && sizeof(logic) == 24);
    assert(offsetof(svLogicVecVal, bval) == 4);
    svPutBitselBit(bits, 31, sv_1);
    svPutBitselBit(bits, 32, sv_1);
    svPutBitselBit(bits, 64, sv_1);
    assert(bits[0] == 0x80000000u && bits[1] == 1 && bits[2] == 1);
    svPutBitselBit(bits, 32, sv_0);
    assert(svGetBitselBit(bits, 31) && !svGetBitselBit(bits, 32) && svGetBitselBit(bits, 64));
    svPutBitselLogic(logic, 31, sv_x);
    svPutBitselLogic(logic, 32, sv_z);
    svPutBitselLogic(logic, 33, sv_1);
    assert(logic[0].aval == 0x80000000u && logic[0].bval == 0x80000000u);
    assert(logic[1].aval == 2 && logic[1].bval == 1);
    assert(svGetBitselLogic(logic, 31) == sv_x && svGetBitselLogic(logic, 32) == sv_z);
    svPutBitselLogic(logic, 32, sv_0);
    assert(svGetBitselLogic(logic, 32) == sv_0 && svGetBitselLogic(logic, 33) == sv_1);
    return 0;
}
