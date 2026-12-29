module Pairs(input logic clk, input logic [7:0] d, output logic [7:0] q);
    logic [7:0] unused;
    always @(posedge clk) begin
        unused <= ~d;
        q <= d;
    end
endmodule
