module NbaPass(input logic [3:0] d, input logic clk,
               output wire [3:0] q, direct, stored, output logic [3:0] registered);
`ifndef PORTS_ONLY
    assign q = d;
    wire [3:0] inverted;
    assign inverted = ~(d | 4'b0001);
    assign direct = {inverted[3:2], inverted[1], 1'b0};
    assign stored = ~registered;
    always @(posedge clk) registered <= d;
`endif
endmodule
