module Accumulator(input logic clock, reset, input logic [7:0] data, output logic [7:0] total);
endmodule
module boundary;
    bit clk, reset;
    logic [7:0] data = 0;
    logic [7:0] total;
    Accumulator dut(clk, reset, data, total);
    initial begin
        #1;
        data = 8'hxz;
        #1;
        $fatal(1, "unknown value was lost");
    end
endmodule
