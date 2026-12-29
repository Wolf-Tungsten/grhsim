module Driven(
    input logic update,
    output logic [7:0] slice, ascending, row, nested, direct, indirect,
                       complete, whole_range, packed_row
);
    wire [7:0] value = update ? 8'h5a : 8'b10xz01zx;
    assign slice = value;
    assign ascending = value;
    assign row = value;
    assign nested = value;
    assign direct = value;
    assign indirect = value;
    assign complete = value;
    assign whole_range = value;
    assign packed_row = value;
endmodule
