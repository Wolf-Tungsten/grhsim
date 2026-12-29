import "DPI-C" function void sampled(input int data);
module Host(input logic clock, input logic [31:0] data);
  always @(posedge clock) sampled(data);
endmodule
