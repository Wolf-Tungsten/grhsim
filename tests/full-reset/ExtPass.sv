module ExtPass(
  input [7:0] a,
  output [7:0] y
);
  assign y = a ^ 8'h55;
endmodule
