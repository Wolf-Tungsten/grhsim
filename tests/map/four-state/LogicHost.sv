module LogicHost(input logic clk, input logic [63:0] data,
                 output wire [63:0] low, high, extra, output wire [2:0] flags);
    import "DPI-C" function logic host_logic(
        input logic bit_in, input logic [129:0] src, output logic [129:0] dst,
        input logic [0:0] one, input bit [0:0] en, input integer word_in,
        input logic signed [32:0] addr, output logic [0:0] one_out,
        output bit [0:0] en_out, output integer word_out, output logic [7:0] byte_out,
        output logic scalar_out, input logic [7:0] byte_in, input bit [129:0] projected);
    logic [129:0] result;
    logic flag, scalar;
    logic [0:0] one;
    bit [0:0] enabled;
    integer word;
    logic [7:0] octet;
    wire [143:0] payload = {data[10:0], data, ~data[63:32], data[31:0] + 32'd1, data[4:0]};
    wire [129:0] window = payload[134:5];
    always @(posedge clk) begin
        flag = host_logic(data[0], {data[1:0], data, ~data}, result, data[0], data[1],
                          data[31:0], data[48:16], one, enabled, word, octet, scalar, data[63:56],
                          window);
    end
    assign low = result[63:0];
    assign high = result[127:64];
    assign flags = {flag, result[129:128]};
    assign extra = {21'h0, word, octet, one, enabled, scalar};
endmodule
