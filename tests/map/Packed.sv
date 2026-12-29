module Packed(input logic clk, en, last, input logic [31:0] d,
              output logic q1, output logic [1:0] q2,
              output logic [3:0] q4, output logic [7:0] q8,
              output logic [31:0] q32, output logic [31:0] comb,
              output logic [7:0] checks, output logic [43:0] masked,
              output logic [32:0] q33, output logic [62:0] q63,
              output logic [63:0] q64, wide, output logic [3:0] reductions,
              output logic [63:0] total, output logic [32:0] difference, product,
              output logic [11:0] order, output logic [31:0] sum32, diff32, prod32,
              output logic [11:0] order32, output logic [31:0] row,
              output logic [7:0] byte_row);
    logic [31:0] rows [0:2];
    logic [7:0] bytes [0:1][0:2];
    wire [1:0] addr = d[31:30];
    wire signed [1:0] col = d[29:28];
    assign row = rows[addr];
    assign byte_row = bytes[d[27]][col];
    initial q8 = 8'b1zx0_0xz1;
    always @(posedge clk) begin
        if (en) begin
            rows[addr] <= d;
            bytes[d[27]][col] <= d[7:0];
            q1 <= d[0];
            q2 <= d[17:16];
            q4 <= d[3:0];
            q8 <= d[7:0];
            q32 <= d;
            q33 <= {q1, d};
            q63 <= {q32[30:0], d};
            q64 <= {q32, d};
        end
        if (last) begin
            rows[addr][23:16] <= d[15:8];
            q8[5:2] <= d[31:28];
            q32[31:28] <= d[15:12];
            q33[32:30] <= d[20:18];
            q63[48:17] <= d;
            q64[63:32] <= ~d;
        end
    end
    assign comb = q1 ? q32 : {4{q8 ^ d[15:8]}};
    assign checks = {q32 == d, q2 != d[1:0], &q4, ~&q8, |q2, ~|q32, !q4, ^~q2};
    assign wide = q1 ? q64 : {q63, q2[0]} ^ {q33, d[30:0]};
    assign reductions = {&q64, ~|q63, q64 == wide, q33 != wide[52:20]};
    wire [63:0] rhs = {d, q32};
    assign total = q64 + rhs;
    assign difference = q33 - rhs[32:0];
    assign product = q33 * rhs[47:15];
    assign order = {q64 < rhs, q64 <= rhs, q64 > rhs, q64 >= rhs,
                    $signed(q64) < $signed(rhs), $signed(q64) <= $signed(rhs),
                    $signed(q64) > $signed(rhs), $signed(q64) >= $signed(rhs),
                    ^q64, ^~q33, ^q32, ^~q2};
    assign sum32 = q32 + d;
    assign diff32 = q32 - d;
    assign prod32 = q32 * d;
    assign order32 = {q32 < d, q32 <= d, q32 > d, q32 >= d,
                      $signed(q32) < $signed(d), $signed(q32) <= $signed(d),
                      $signed(q32) > $signed(d), $signed(q32) >= $signed(d),
                      ^q32, ^~q32, ^d, ^~d};
    // Bitwise inversion consumes Z, so all four constant arm cases have
    // only 0/1/X inputs. The register and q outputs can still retain Z.
    wire sel = ~q1;
    wire [7:0] term = ~q8;
    assign masked = {sel ? term : 8'h00, sel ? term : 8'hff,
                     sel ? 8'h00 : term, sel ? 8'hff : term,
                     sel ? term : ~d[7:0],
                     sel ? term[0] : 1'b0, sel ? term[1] : 1'b1,
                     sel ? 1'b0 : term[2], sel ? 1'b1 : term[3]};
endmodule
