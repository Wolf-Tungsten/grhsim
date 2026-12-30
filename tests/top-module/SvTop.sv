module SvTop(
  input logic [7:0] data, output logic [7:0] out,
  input logic clock,
  input logic [3:0][8:0] narrow_lanes,
  input logic [7:0][8:0] wide_lanes,
  output logic [35:0] narrow,
  output logic [71:0] wide
);
  Child child(.data(data), .out(out));
  always_ff @(posedge clock) begin
    narrow <= narrow_lanes;
    wide <= wide_lanes;
  end
endmodule
