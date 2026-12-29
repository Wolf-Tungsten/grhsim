#include "svdpi.h"

extern "C" svLogic translate_bit(svLogic value, svLogic* next, svLogic* carry) {
    *next = (value + 1) & 3;
    *carry ^= 2;
    return value;
}

extern "C" int translate_words(const svLogicVecVal* src, svLogicVecVal* dst, svLogicVecVal* scratch,
                               const svBitVecVal* enables, svBitVecVal* back) {
    for (unsigned i = 0; i < 5; ++i) {
        dst[i].aval = src[i].aval ^ (0xaaaaaaaau >> i);
        dst[i].bval = src[i].bval ^ (0x55555555u << i);
    }
    for (unsigned i = 0; i < 3; ++i) {
        scratch[i].aval ^= 0x80000001u;
        scratch[i].bval ^= 0x3cu;
    }
    back[0] = ~enables[0];
    back[1] = ~enables[1];
    return (src[4].aval & 3) | ((src[4].bval & 3) << 2);
}

extern "C" void translate_slices(const svLogicVecVal* data, svLogicVecVal* result,
                                 const svLogicVecVal* s, svLogicVecVal* flag, const svBitVecVal* b,
                                 svLogic* carry, svLogicVecVal* extended, svLogicVecVal* flattened) {
    result->aval = data->aval ^ 0x81234567u;
    result->bval = data->bval ^ 0x183c552au;
    flag->aval = s->aval ^ *b;
    flag->bval = s->bval;
    *carry = (*carry + 1) & 3;
    extended->aval = (s->aval << 3) | 5;
    extended->bval = (s->bval << 3) | 2;
    *flattened = *extended;
}
