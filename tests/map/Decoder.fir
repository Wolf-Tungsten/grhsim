FIRRTL version 6.0.0
circuit Decoder :
  public module Decoder :
    input nf : UInt<3>
    input lmul : UInt<3>
    input sew : UInt<3>
    input instr : UInt<32>
    input word : UInt<64>
    input extra : UInt<1>
    output mixed : UInt<4>
    output repeated : UInt<4>
    output conflict : UInt<4>
    output sparse : UInt<4>
    output full : UInt<4>
    output overflow : UInt<4>

    ; Static slices of a shared 41-bit decoder word and its complement.
    node fields = cat(cat(nf, lmul), cat(sew, instr))
    node neg = not(fields)
    node upper = cat(cat(bits(fields, 40, 40), bits(neg, 38, 38)), cat(bits(fields, 37, 37), bits(neg, 35, 35)))
    node lower = cat(cat(bits(fields, 34, 34), bits(neg, 32, 32)), cat(bits(fields, 31, 31), bits(neg, 0, 0)))
    node allFields = cat(upper, lower)
    node same = cat(cat(bits(fields, 40, 40), bits(fields, 40, 40)), lower)
    node opposite = cat(cat(bits(fields, 40, 40), not(bits(fields, 40, 40))), lower)
    connect mixed, cat(cat(andr(allFields), orr(allFields)), cat(not(andr(allFields)), not(orr(allFields))))
    connect repeated, cat(cat(andr(same), orr(same)), cat(not(andr(same)), not(orr(same))))
    connect conflict, cat(cat(andr(opposite), orr(opposite)), cat(not(andr(opposite)), not(orr(opposite))))

    ; Exercise bit 63 and every bit of a 64-bit mask. Reverse the full selection.
    node partial = cat(cat(bits(word, 63, 63), not(bits(word, 61, 61))), cat(bits(word, 32, 32), bits(word, 0, 0)))
    connect sparse, cat(cat(andr(partial), orr(partial)), cat(not(andr(partial)), not(orr(partial))))
    node q0 = cat(cat(bits(word, 0, 0), bits(word, 1, 1)), cat(bits(word, 2, 2), bits(word, 3, 3)))
    node q1 = cat(cat(bits(word, 4, 4), bits(word, 5, 5)), cat(bits(word, 6, 6), bits(word, 7, 7)))
    node q2 = cat(cat(bits(word, 8, 8), bits(word, 9, 9)), cat(bits(word, 10, 10), bits(word, 11, 11)))
    node q3 = cat(cat(bits(word, 12, 12), bits(word, 13, 13)), cat(bits(word, 14, 14), bits(word, 15, 15)))
    node q4 = cat(cat(bits(word, 16, 16), bits(word, 17, 17)), cat(bits(word, 18, 18), bits(word, 19, 19)))
    node q5 = cat(cat(bits(word, 20, 20), bits(word, 21, 21)), cat(bits(word, 22, 22), bits(word, 23, 23)))
    node q6 = cat(cat(bits(word, 24, 24), bits(word, 25, 25)), cat(bits(word, 26, 26), bits(word, 27, 27)))
    node q7 = cat(cat(bits(word, 28, 28), bits(word, 29, 29)), cat(bits(word, 30, 30), bits(word, 31, 31)))
    node q8 = cat(cat(bits(word, 32, 32), bits(word, 33, 33)), cat(bits(word, 34, 34), bits(word, 35, 35)))
    node q9 = cat(cat(bits(word, 36, 36), bits(word, 37, 37)), cat(bits(word, 38, 38), bits(word, 39, 39)))
    node q10 = cat(cat(bits(word, 40, 40), bits(word, 41, 41)), cat(bits(word, 42, 42), bits(word, 43, 43)))
    node q11 = cat(cat(bits(word, 44, 44), bits(word, 45, 45)), cat(bits(word, 46, 46), bits(word, 47, 47)))
    node q12 = cat(cat(bits(word, 48, 48), bits(word, 49, 49)), cat(bits(word, 50, 50), bits(word, 51, 51)))
    node q13 = cat(cat(bits(word, 52, 52), bits(word, 53, 53)), cat(bits(word, 54, 54), bits(word, 55, 55)))
    node q14 = cat(cat(bits(word, 56, 56), bits(word, 57, 57)), cat(bits(word, 58, 58), bits(word, 59, 59)))
    node q15 = cat(cat(bits(word, 60, 60), bits(word, 61, 61)), cat(bits(word, 62, 62), bits(word, 63, 63)))
    node reverse = cat(cat(cat(cat(q0, q1), cat(q2, q3)), cat(cat(q4, q5), cat(q6, q7))), cat(cat(cat(q8, q9), cat(q10, q11)), cat(cat(q12, q13), cat(q14, q15))))
    connect full, cat(cat(andr(reverse), orr(reverse)), cat(not(andr(reverse)), not(orr(reverse))))

    ; A 65-bit source must fall back without wrapping bit 64 to bit 0.
    node larger = cat(extra, word)
    node outside = cat(cat(bits(larger, 64, 64), not(bits(larger, 63, 63))), cat(bits(larger, 32, 32), bits(larger, 0, 0)))
    connect overflow, cat(cat(andr(outside), orr(outside)), cat(not(andr(outside)), not(orr(outside))))
