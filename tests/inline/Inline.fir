FIRRTL version 6.0.0
circuit Inline :%[[
  {"class":"circt.FullResetAnnotation","target":"~|Stage>rst","resetType":"async"},
  {"class":"firrtl.transforms.BlackBoxInlineAnno","target":"~|Gate","name":"Gate.sv","text":"module Gate(input en, input clk, output q);\n`ifdef BYPASS\nassign q = clk;\n`else\nassign q = clk & en;\n`endif\nendmodule\n"},
  {"class":"firrtl.transforms.BlackBoxInlineAnno","target":"~|GateAlt","name":"Gate.sv","text":"module Gate(input en, input clk, output q);\nassign q = clk & en;\nendmodule\n"},
  {"class":"firrtl.transforms.BlackBoxInlineAnno","target":"~|Product","name":"Product.sv","text":"module Product(input [8:0] a, input [9:0] b, output [18:0] direct, shifted);\n  function automatic [18:0] product(input reg [8:0] lhs, input reg [9:0] rhs);\n    reg signed [8:0] left;\n    reg signed [9:0] right;\n    reg signed [18:0] result;\n    begin\n      left = $signed(lhs);\n      right = $signed(rhs);\n      result = left * right;\n      product = $unsigned(result);\n    end\n  endfunction\n  assign direct = product(a, b);\n  assign shifted = product(a ^ 9'h100, b ^ 10'h200);\nendmodule\n"}
]]
  extmodule Gate :
    input en : UInt<1>
    input clk : UInt<1>
    output q : UInt<1>
    defname = Gate
  extmodule GateAlt :
    input en : UInt<1>
    input clk : UInt<1>
    output q : UInt<1>
    defname = Gate
  extmodule Product :
    input a : UInt<9>
    input b : UInt<10>
    output direct : UInt<19>
    output shifted : UInt<19>
    defname = Product
  module Stage :
    input clock : Clock
    input rst : Reset
    output result : UInt<8>
    regreset held : UInt<8>, clock, rst, UInt<8>(13)
    connect held, UInt<8>(42)
    connect result, held
  public module Inline :
    input clock : Clock
    input rst : Reset
    input a : UInt<9>
    input b : UInt<10>
    output direct : UInt<19>
    output shifted : UInt<19>
    output result : UInt<8>
    output gates : UInt<2>
    inst stage of Stage
    connect stage.clock, clock
    connect stage.rst, rst
    connect result, stage.result
    inst product of Product
    connect product.a, a
    connect product.b, b
    connect direct, product.direct
    connect shifted, product.shifted
    inst first of Gate
    inst second of GateAlt
    connect first.clk, asUInt(clock)
    connect first.en, bits(a, 0, 0)
    connect second.clk, asUInt(clock)
    connect second.en, bits(b, 0, 0)
    connect gates, cat(first.q, second.q)
