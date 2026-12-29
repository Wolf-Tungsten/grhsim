module matrix_rtl(
    input logic signed [7:0] a [4:3][-1:0],
    input logic [7:0] b [2],
    output wire [7:0] y [2:1][0:1],
    output wire [7:0] sums [6:7]
);
    assign y[2][0] = a[4][-1] + b[0];
    assign y[2][1] = a[4][0] - b[1];
    assign y[1][0] = a[3][-1] ^ b[1];
    assign y[1][1] = a[3][0] | b[0];
    assign sums[6] = a[4][-1] + a[4][0];
    assign sums[7] = a[3][-1] + a[3][0];
endmodule

module partition_matrix;
    logic signed [7:0] x [0:1][9:8];
    logic [7:0] v [3:2];
    wire [7:0] y [0:1][1:0];
    wire [7:0] sums [2];
    matrix_rtl dut(.a(x), .b(v), .y(y), .sums(sums));
    initial begin
        x = '{'{8'h81, 8'h22}, '{8'h34, 8'h50}};
        v = '{8'h03, 8'h06};
        #1;
        if ({y[0][1], y[0][0], y[1][1], y[1][0], sums[0], sums[1]} !== 48'h841c3253a384)
            $fatal(1, "matrix order %h %h %h %h %h %h", y[0][1], y[0][0], y[1][1], y[1][0], sums[0], sums[1]);
        x[1][8] = 8'h70;
        v[3] = 8'h05;
        #1;
        if ({y[0][1], y[0][0], y[1][1], y[1][0], sums[0], sums[1]} !== 48'h861c3275a3a4)
            $fatal(1, "matrix update");
        $display("G4 matrix ok");
        $finish;
    end
endmodule
