module wide_array(
    input logic signed [256:0] a [4:3][-1:0],
    input logic tag,
    input logic [64:0] b [2],
    output wire [127:0] pair [1:0],
    output wire flag,
    output wire signed [256:0] y [2:1][0:1],
    output wire [64:0] echo [2]
);
    assign pair[1] = {a[4][-1][191:128], b[0][63:0]};
    assign pair[0] = {a[3][0][255:192], b[1][63:0]};
    assign flag = tag ^ a[4][-1][256];
    assign y[2][0] = a[4][-1];
    assign y[2][1] = a[4][0];
    assign y[1][0] = a[3][-1];
    assign y[1][1] = a[3][0];
    assign echo[0] = b[0];
    assign echo[1] = b[1];
endmodule

module partition_wide;
    logic signed [256:0] x [0:1][9:8];
    logic [64:0] p, q;
    bit tag;
    wire [127:0] pair [2];
    wire flag;
    wire signed [256:0] y [0:1][1:0];
    wire [64:0] echo [2];
    wide_array dut(.a(x), .tag(tag), .b('{p, q}), .pair(pair), .flag(flag), .y(y), .echo(echo));
    initial begin
        x[0][9] = {1'b1, 64'h1020, 64'hfeedfacecafe0001, 64'h4567, 64'h89ab};
        x[0][8] = -257'sd3;
        x[1][9] = 257'd1 << 64;
        x[1][8] = {64'hdeadc0de01234567, 192'haced};
        p = 65'h1_0123456789abcdef;
        q = 65'h0_9876543210abcdef;
        tag = 1;
        if ($test$plusargs("UNKNOWN")) begin
            x[0][8] = {1'bx, 64'hdeadbeef, 64'hz, 128'h1234};
            #1;
            if (y[0][0] !== {1'b0, 64'hdeadbeef, 64'b0, 128'h1234})
                $fatal(1, "wide X/Z mapping");
            $display("G4 wide unknown ok");
            $finish;
        end
        repeat (2) begin
            #1;
            if (y[0][1] !== x[0][9] || y[0][0] !== x[0][8] ||
                y[1][1] !== x[1][9] || y[1][0] !== x[1][8] ||
                echo[0] !== p || echo[1] !== q || flag !== (tag ^ x[0][9][256]) ||
                pair[0] !== 128'hfeedfacecafe0001_0123456789abcdef ||
                pair[1] !== 128'hdeadc0de01234567_9876543210abcdef)
                $fatal(1, "wide array mismatch");
            $display("G4 wide %b %b %b", flag, echo[1][64], y[1][1][128]);
            x[0][9] = x[0][9] ^ (257'd1 << 256);
            x[1][9] = x[1][9] ^ (257'd1 << 128);
            q = q ^ (65'd1 << 64);
        end
        $finish;
    end
endmodule
