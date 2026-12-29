import "DPI-C" function int guarded_read(input int index);
import "DPI-C" function void guarded_write(input int value);
module Guarded(input logic clk, en, input logic [7:0] data, divisor,
               output logic [7:0] q, r, quotient, powerup, delayed,
               output logic [31:0] stamp, previous);
    initial begin
        q = 0;
        r = 0;
        delayed = 0;
        stamp = 0;
        previous = 0;
    end
    assign quotient = data / divisor;
    always @(posedge clk) begin
        powerup <= data;
        delayed <= powerup;
        if (en) q <= quotient;
        r <= q;
        stamp <= guarded_read(data);
        previous <= stamp;
        guarded_write(stamp);
    end
endmodule
