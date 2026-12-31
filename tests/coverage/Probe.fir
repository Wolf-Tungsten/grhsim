FIRRTL version 6.0.0
circuit CoverageProbe :
  public module CoverageProbe :
    input a : UInt<1>
    input b : UInt<1>
    output q : UInt<1>
    when a :
      connect q, mux(and(a, b), UInt<1>(1), UInt<1>(0))
    else :
      connect q, UInt<1>(0)
