#ifndef GRHSIM_SVDPI_H
#define GRHSIM_SVDPI_H

#include <stdint.h>

typedef uint8_t svScalar;
typedef svScalar svBit;
typedef svScalar svLogic;
typedef uint32_t svBitVecVal;

#define sv_0 0
#define sv_1 1
#define sv_z 2
#define sv_x 3
#define SV_PACKED_DATA_NELEMS(width) (((width) + 31) / 32)

#ifndef VPI_VECVAL
#define VPI_VECVAL
typedef struct t_vpi_vecval {
    uint32_t aval;
    uint32_t bval;
} s_vpi_vecval, *p_vpi_vecval;
#endif
typedef s_vpi_vecval svLogicVecVal;

static inline svBit svGetBitselBit(const svBitVecVal *words, int index) {
    return (svBit)((words[index / 32] >> (index % 32)) & 1u);
}

static inline void svPutBitselBit(svBitVecVal *words, int index, svBit value) {
    const uint32_t mask = UINT32_C(1) << (index % 32);
    svBitVecVal *word = words + index / 32;
    *word = (value & 1u) ? (*word | mask) : (*word & ~mask);
}

static inline svLogic svGetBitselLogic(const svLogicVecVal *words, int index) {
    const svLogicVecVal *word = words + index / 32;
    const int shift = index % 32;
    return (svLogic)(((word->aval >> shift) & 1u) | (((word->bval >> shift) & 1u) << 1));
}

static inline void svPutBitselLogic(svLogicVecVal *words, int index, svLogic value) {
    svLogicVecVal *word = words + index / 32;
    const uint32_t mask = UINT32_C(1) << (index % 32);
    word->aval = (value & 1u) ? (word->aval | mask) : (word->aval & ~mask);
    word->bval = (value & 2u) ? (word->bval | mask) : (word->bval & ~mask);
}

#endif
