FIRRTL version 6.0.0
circuit Accumulator :
  extmodule Adder :
    input a : UInt<8>
    input b : UInt<8>
    output sum : UInt<8>
    defname = Adder

  public module Accumulator :
    input clock : Clock
    input reset : UInt<1>
    input data : UInt<8>
    output total : UInt<8>

    regreset value : UInt<8>, clock, reset, UInt<8>(0)
    inst adder of Adder
    connect adder.a, value
    connect adder.b, data
    connect value, adder.sum
    connect total, value
