module WideFields(input wire [15:0] bits, input wire clk,
                  output wire first, output wire [6:0] field,
                  output wire [3:0] up, down, output logic saved);
    assign {first, field, up, down} = bits;
    always @(posedge clk) saved <= bits[11];
endmodule

module WidePort(input logic [0:129] a, input logic signed [64:0] s,
                input bit [127:0] b, input logic clk,
                output wire [129:0] echo, output wire signed [64:0] mirror,
                output logic [127:0] stored, output wire tag,
                output wire [16:0] picks, output logic [4:19] patch,
                output wire [4:19] links, output logic [4:19] edit, output wire [23:0] reads,
                output logic [19:4] reverse_edit, output logic [11:-4] signed_edit,
                output logic [15:0] wide_edit, output wire saved,
                output wire [31:0] rows, output wire [15:0] fields,
                output wire [11:0] biased, output wire [63:0] patches);
    assign echo = a;
    assign mirror = {s[64], s[63:0] ^ b[127:64]};
    assign tag = a[0] ^ s[64];
    wire [4:133] offset;
    wire [7:0] idx;
    assign offset = a;
    assign idx = {4'b0001, b[3:0]};
    assign picks = {offset[idx +: 8], offset[idx -: 8], a[b[1:0]]};
    WideFields split(.bits(a[0:15]), .clk(clk), .saved(saved),
                     .first(links[4]), .field(links[5:11]),
                     .up(links[12 +: 4]), .down(links[19 -: 4]));
    wire [4:0] addr = s[4:0];
    wire [19:4] reverse_links = links;
    wire [11:-4] signed_links = links;
    wire signed [4:0] pos = s[4:0];
    wire [15:0] wide_links = links;
    wire [1:4][3:0] lanes = links;
    assign fields = {lanes[s[2:0] +: 2], lanes[s[2:0] -: 2]};
    wire [12:-3] narrow = links;
    wire integer word = {links, ~links};
    assign biased = {narrow[s[3:0] -: 4], signed_links[-2 +: 4], word[addr -: 4]};
    logic [4:19] mem [0:1];
    logic [19:4] reverse_mem [0:1];
    logic [1:4][3:0] up_lanes, down_lanes;
    assign patches = {reverse_mem[0], reverse_mem[1], up_lanes, down_lanes};
    assign rows = {mem[0], mem[1]};
    assign reads = {links[addr +: 4], links[addr -: 4], reverse_links[addr -: 4],
                    signed_links[pos +: 4], signed_links[pos -: 4], wide_links[s[31:0] -: 4]};
    always @(posedge clk) begin
        stored <= {a[2:65], b[63:0]};
        patch[4] <= s[64];
        patch[5:8] <= a[2:5];
        patch[9 +: 4] <= b[3:0];
        patch[16 + b[1:0] -: 4] <= a[124:127];
        edit[addr +: 4] <= a[4:7];
        reverse_edit[addr -: 4] <= a[4:7];
        signed_edit[pos +: 4] <= a[4:7];
        wide_edit[s[31:0] -: 4] <= a[4:7];
        mem[s[0]][addr +: 4] <= a[4:7];
        reverse_mem[s[0]][addr -: 4] <= a[4:7];
        up_lanes[s[2:0] +: 2] <= a[4:11];
        down_lanes[s[2:0] -: 2] <= a[4:11];
    end
endmodule
