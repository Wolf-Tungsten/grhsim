module SvTop(input logic [7:0] data, output logic [7:0] out);
  Child child(.data(data), .out(out));
endmodule
