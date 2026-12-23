FIRRTL version 3.3.0
circuit Ram :
  module Ram :
    input clock : Clock
    input addr : UInt<28>
    input wen : UInt<1>
    input data : UInt<64>
    output out : UInt<64>
    cmem mem : UInt<64> [268435456]
    read mport r = mem[addr], clock
    when wen :
      write mport w = mem[addr], clock
      connect w, data
    connect out, r
