FIRRTL version 6.0.0
circuit Mem :
  module Stage :
    input clock : Clock
    input en : UInt<1>
    input data : UInt<8>
    output result : UInt<64>
    reg held : UInt<64>, clock
    when en :
      connect held, pad(data, 64)
    connect result, held

  module Quiet :
    input clock : Clock
    input en : UInt<1>
    input data : UInt<8>
    output result : UInt<64>
    reg held : UInt<63>, clock
    when en :
      connect held, pad(data, 63)
    connect result, pad(held, 64)

  public module Mem :
    input clock : Clock
    input reset : AsyncReset
    input enable : UInt<1>
    input address : UInt<14>
    input data : UInt<8>
    output result : UInt<8>
    output q : UInt<8>
    output disabled : UInt<64>
    output tiedRandom : UInt<64>
    output live : UInt<64>
    inst quiet of Quiet
    connect quiet.clock, clock
    connect quiet.en, UInt<1>(0)
    connect quiet.data, data
    connect disabled, quiet.result
    inst tied of Stage
    connect tied.clock, clock
    connect tied.en, UInt<1>(0)
    connect tied.data, data
    connect tiedRandom, tied.result
    inst gated of Stage
    connect gated.clock, clock
    connect gated.en, enable
    connect gated.data, data
    connect live, gated.result
    cmem storage : UInt<8>[16384]
    write mport writer = storage[address], clock
    when enable :
      connect writer, data
    read mport reader = storage[address], clock
    connect result, reader
    regreset value : UInt<8>, clock, reset, UInt<8>(17)
    connect value, data
    connect q, value
