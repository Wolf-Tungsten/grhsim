FIRRTL version 6.0.0
circuit Hierarchy :
  module Stage :
    input clock : Clock
    input bus : { payload : { data : UInt<8> } }
    output result : { data : UInt<8> }
    reg saved : { data : UInt<8> }, clock
    connect saved.data, bus.payload.data
    connect result.data, saved.data

  module Pipeline :
    input clock : Clock
    input data : UInt<8>
    output result : UInt<8>
    inst stage of Stage
    connect stage.clock, clock
    connect stage.bus.payload.data, data
    connect result, stage.result.data

  public module Hierarchy :
    input clock : Clock
    input bus : { payload : { data : UInt<8> } }
    output result : { data : UInt<8> }
    inst pipeline of Pipeline
    connect pipeline.clock, clock
    connect pipeline.data, bus.payload.data
    connect result.data, pipeline.result
