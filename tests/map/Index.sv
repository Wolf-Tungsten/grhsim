module IndexTap(input wire first, input wire [3:0] field, output wire [4:0] result);
    assign result = {first, field};
endmodule

module Index(input logic clk, input logic [8:23] a, input logic [23:8] d,
             input logic [1:0] lane, input logic [3:0] probe,
             output wire [4:0] tap, output wire [7:0] picks, output wire narrow,
             output logic [8:23] saved, output logic [23:8] mirror,
             output wire [15:0] vector, output wire [3:0] element);
    wire [0:15] zero_based;
    logic [1:4][3:0] lanes;
    assign vector = lanes;
    assign element = lanes[{1'b0, lane} + 3'd1];
    assign zero_based = a;
    assign narrow = zero_based[lane];
    IndexTap t(.first(a[8]), .field(a[13:16]), .result(tap));
    assign picks = {a[8 + lane +: 4], d[23 - lane -: 4]};
    always @(posedge clk) begin
        saved[8] <= a[23];
        saved[9:12] <= d[11:8];
        saved[13 +: 4] <= a[16 -: 4];
        saved[20 + lane -: 4] <= probe;
        mirror[23] <= d[8];
        mirror[22:19] <= a[20:23];
        mirror[18 -: 4] <= d[15 +: 4];
        mirror[11 - lane +: 4] <= probe;
        lanes[{1'b0, lane} +: 2] <= {a[11:14], probe};
        lanes[3] <= a[8:11];
    end
endmodule
