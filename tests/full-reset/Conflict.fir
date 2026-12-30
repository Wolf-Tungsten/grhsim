FIRRTL version 6.0.0
circuit Conflict :%[[
  {"class":"circt.FullResetAnnotation","target":"~|DomA>arst","resetType":"async"},
  {"class":"circt.FullResetAnnotation","target":"~|DomS>srst","resetType":"sync"}
]]
  module Shared :
    input clock : Clock
    reg r : UInt<4>, clock
  module DomA :
    input clock : Clock
    input arst : AsyncReset
    inst s of Shared
    connect s.clock, clock
  module DomS :
    input clock : Clock
    input srst : UInt<1>
    inst s of Shared
    connect s.clock, clock
  public module Conflict :
    input clock : Clock
    input arst : AsyncReset
    input srst : UInt<1>
    inst a of DomA
    connect a.clock, clock
    connect a.arst, arst
    inst s of DomS
    connect s.clock, clock
    connect s.srst, srst
