module Tap(input logic [15:0] data, output logic [15:0] result);
  assign result = data ^ 16'h55aa;
endmodule

module Trace(input logic clock, input logic [15:0] data,
             output logic [15:0] result, output logic [31:0] sampled);
  for (genvar index = 0; index < 4096; ++index) begin : lane
    wire [15:0] sum = data + 16'(index);
    wire [15:0] mixed = sum ^ (sum >> 3);
    wire [15:0] value;
    Tap tap(mixed, value);
  end
  for (genvar index = 0; index < 2; ++index) begin : capture
    logic [15:0] saved;
    always_ff @(posedge clock) saved <= data + 16'(index);
    assign sampled[16*index+:16] = saved;
  end
  assign result = lane[4095].value;
endmodule
