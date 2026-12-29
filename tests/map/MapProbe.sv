module MapProbe(input logic a, b, clk,
                output logic band, bor, bxor, inv, eq, same, sel,
                output logic [3:0] pos, neg, literal);
    assign band = a & b;
    assign bor = a | b;
    assign bxor = a ^ b;
    assign inv = ~a;
    assign eq = a == b;
    assign same = a === b;
    assign sel = clk ? a : b;
    assign literal = 4'b10xz;
    initial pos = 0;
    initial neg = 0;
    always @(posedge clk) pos <= pos + 4'd1;
    always @(negedge clk) neg <= neg + 4'd1;
endmodule
