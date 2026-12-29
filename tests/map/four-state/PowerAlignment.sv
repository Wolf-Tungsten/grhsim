module PowerAlignment(
    input logic clk,
    input logic [1:0] addr,
    input logic [31:0] data,
    output logic [63:0] words, row_lo, row_hi, wide_lo, wide_hi,
    output logic [1:0] row_top, wide_top,
    output logic [31:0] fixed_values,
    output logic [23:0] nets
);
    reg [31:0] legacy;
    logic [31:0] modern;
    logic [129:0] mem [0:3];
    logic [129:0] wide;
    logic [7:0] declared = 8'b01xz10zx;
    logic [7:0] assigned, all_x, all_z;
    wire [7:0] literal, high_z;
    logic [7:0] driven;
    assign literal = 8'b10zx01xz;
    assign driven = 8'b01xz10zx;
    assign high_z = 'z;

    initial begin
        assigned = 8'b10zx01xz;
        all_x = 'x;
        all_z = 'z;
        wide = 130'hx_zx01_89xz_fedc_001x_xz01_89zx_fedc_001z;
        mem[1] = 130'h3_0123_4567_89ab_cdef_fedc_ba98_7654_3210;
        mem[2] = 130'hz_xz01_23zx_fedc_zx01_zx89_0123_4567_xz89;
    end

    always @(posedge clk) begin
        legacy <= data;
        modern <= data;
        mem[addr] <= {data[1:0], {4{data}}};
        wide <= {data[31:30], {4{data}}};
        declared <= data[15:8];
        assigned <= data[7:0];
        all_x <= data[31:24];
        all_z <= data[23:16];
    end
    assign words = {legacy, modern};
    assign {row_top, row_hi, row_lo} = mem[addr];
    assign {wide_top, wide_hi, wide_lo} = wide;
    assign fixed_values = {all_x, all_z, declared, assigned};
    assign nets = {literal, driven, high_z};
endmodule
