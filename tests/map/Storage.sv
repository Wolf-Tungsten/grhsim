module Storage(input logic clk, en, input logic [1:0] addr,
               input logic [3:0] data,
               output logic [3:0] q, r, sum, shifted,
               output logic selected, equal, reduced, both, less, truth, inverted);
    logic [3:0] mem [0:2];
    always_ff @(posedge clk) begin
        if (en) begin
            mem[addr] <= data;
            q <= data;
        end
    end
    assign r = mem[addr];
    assign sum = data + 4'd2;
    assign shifted = data << addr;
    assign selected = data[addr];
    assign equal = data == 4'b1101;
    assign reduced = &data;
    assign both = data && addr;
    assign less = data < 4'd10;
    assign truth = data ? 1'b1 : 1'b0;
    assign inverted = !data;
endmodule
