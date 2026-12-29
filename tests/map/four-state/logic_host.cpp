#include "svdpi.h"

#include <cstdio>

extern "C" svLogic host_logic(svLogic bit_in, const svLogicVecVal* src, svLogicVecVal* dst,
                              const svLogicVecVal* one, const svBitVecVal* en,
                              const svLogicVecVal* word_in, const svLogicVecVal* addr,
                              svLogicVecVal* one_out, svBitVecVal* en_out, svLogicVecVal* word_out,
                              svLogicVecVal* byte_out, svLogic* scalar_out, const svLogicVecVal* byte_in,
                              const svBitVecVal* projected) {
    std::printf("HOST C %u", unsigned(bit_in));
    for (unsigned i = 0; i < 5; ++i) {
        const unsigned mask = i == 4 ? 3u : ~0u;
        std::printf(" %08x/%08x", src[i].aval & mask, src[i].bval & mask);
        dst[i].aval = src[i].aval ^ (0x12345678u >> (3 * i));
        dst[i].bval = src[i].bval ^ (0x9abcdef0u >> (2 * i));
    }
    for (unsigned i = 0; i < 5; ++i)
        std::printf(" %08x", projected[i] & (i == 4 ? 3u : ~0u));
    std::printf(" %u/%u %u %08x/%08x %u/%u %02x/%02x\n", one->aval & 1, one->bval & 1,
                *en & 1, word_in->aval, word_in->bval, addr[1].aval & 1, addr[1].bval & 1,
                byte_in->aval & 255, byte_in->bval & 255);
    one_out->aval = ~one->aval & 1u;
    one_out->bval = ~one->bval & 1u;
    *en_out = ~*en & 1u;
    word_out->aval = word_in->aval ^ addr[0].aval;
    word_out->bval = word_in->bval ^ addr[0].bval;
    byte_out->aval = ~byte_in->aval;
    byte_out->bval = ~byte_in->bval;
    *scalar_out = bit_in ^ 1;
    return bit_in ^ 2;
}
