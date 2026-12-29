FIRRTL version 6.0.0
circuit Shape :
  public module Shape :
    input sel : UInt<1>
    input idx : UInt<1>
    input x : UInt<8>[2]
    input y : UInt<8>[2]
    input single : UInt<1>[1]
    input other : UInt<1>[1]
    output selected : UInt<1>
    output result : UInt<8>
    node vec = mux(sel, x, y)
    connect result, vec[idx]
    node small = mux(sel, single, other)
    connect selected, small[0]
