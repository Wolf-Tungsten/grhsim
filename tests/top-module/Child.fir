FIRRTL version 6.0.0
circuit Child :
  public module Child :
    input data : UInt<8>
    output out : UInt<8>
    connect out, not(data)
