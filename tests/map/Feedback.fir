FIRRTL version 6.0.0
circuit Feedback :
  module Link :
    input bits_in : UInt<4>
    input force_one : UInt<4>
    output bits_out : UInt<4>
    connect bits_out, or(not(bits_in), force_one)
  public module Feedback :
    input seed : UInt<1>
    input force_one : UInt<4>
    output q : UInt<4>
    ; Each bit depends only on the bit below it.
    inst chain of Link
    connect chain.bits_in, cat(bits(chain.bits_out, 2, 0), seed)
    connect chain.force_one, force_one
    connect q, chain.bits_out
