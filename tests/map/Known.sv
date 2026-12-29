module Known(input logic clk, sel, input logic [3:0] data,
             output logic [3:0] count, first, second, chosen, quotient, remainder,
             output logic exact, picked, full_index, low_index,
             output logic [3:0] routed, computed);
    initial begin
        count = 0;
        first = 0;
        second = 0;
    end
    always @(posedge clk) begin
        count <= count + 4'd1;
        first <= sel ? data : second;
        second <= first;
    end
    assign exact = sel === 1'b1;
    assign chosen = exact ? data : count;
    assign quotient = 4'd13 / count;
    assign remainder = 4'd13 % count;
    wire [3:0] pattern = 4'b1010;
    assign picked = pattern[count];
    assign full_index = pattern[data];
    assign low_index = pattern[data[1:0]];
    assign routed = second & 4'b1111;
    assign computed = sel ? (data ^ 4'b1010) : (second | count);
endmodule
