FIRRTL version 6.0.0
circuit ArgsFir :%[[
  {"class":"firrtl.transforms.BlackBoxInlineAnno","target":"~|Reader","name":"Reader.sv","text":"module Reader #(parameter FORMAT=\"unused=%d\") (output logic [31:0] value); initial if (!$value$plusargs(FORMAT, value)) value = 17; endmodule\n"}
]]
  extmodule Reader :
    output value : UInt<32>
    defname = Reader
    parameter FORMAT = "limit=%d"
  public module ArgsFir :
    output limit : UInt<32>
    inst reader of Reader
    connect limit, reader.value
