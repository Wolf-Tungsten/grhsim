FIRRTL version 6.0.0
circuit Array :
  public module Array :
    input enable : UInt<1>
    input address : UInt<2>
    input data : UInt<8>
    input rd : UInt<2>
    output result : UInt<8>
    wire mem : UInt<8>[3]
    connect mem[0], UInt<8>(0)
    connect mem[1], UInt<8>(1)
    connect mem[2], UInt<8>(2)
    when enable :
      connect mem[address], data
    connect result, mem[rd]
