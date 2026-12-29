module Control(input logic clk, rst_n, en, input logic [3:0] value,
               output logic [3:0] proc, cond, counted,
               output logic [3:0] gated, output logic [3:0] latched,
               output logic [3:0] switched,
               output logic [7:0] extended, output logic [3:0] rotated);
    always_comb begin
        if (en) proc = value;
        else proc = 4'b0101;
        case (en)
            1'b0: switched = 0;
            1'b1: switched = 1;
            default: switched = 2;
        endcase
    end
    assign cond = en ? value : 4'b0101;
    assign extended = $signed(value);
    assign rotated = {value[1:0], value[3:2]};
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) counted <= 4'd0;
        else counted <= counted + 1'b1;
    wire gate = clk & en;
    initial gated = 0;
    always @(posedge gate) gated <= gated + 1'b1;
    always_latch if (en) latched <= value;
endmodule
