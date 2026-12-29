FIRRTL version 6.0.0
circuit Sync :
  public module Sync :
    input clk : Clock
    input en : UInt<1>
    input wr : UInt<1>
    input address : UInt<2>
    input data : UInt<8>
    input divisor : UInt<8>
    output result : UInt<8>
    output quotient : UInt<8>
    output tied : UInt<1>
    smem storage : UInt<8>[4]
    when en :
      rdwr mport port = storage[address], clk
      when wr :
        connect port, data
    connect result, port
    connect quotient, div(data, divisor)
    invalidate tied
