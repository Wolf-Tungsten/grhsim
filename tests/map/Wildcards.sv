module Wildcards(input logic [3:0] x, y, output logic [11:0] result);
    always_comb begin
        result[11] = $signed(x) ==? 2'sb1?;
        result[10] = x inside {2'b1?};
        result[9] = x !=? 4'bx10z;
        result[8] = x ==? 4'bxxxx;
        result[7] = {x, 64'd0} ==? 68'hz_0000_0000_0000_0000;
        result[6] = x ==? 2'b1?;
        casez (x)
            4'b1?0?: result[5] = 1;
            default: result[5] = 0;
        endcase
        casex (x)
            4'bx10?: result[4] = 1;
            default: result[4] = 0;
        endcase
        case (x) inside
            4'b1?0?: result[3:2] = 1;
            [4'd2:4'd6]: result[3:2] = 2;
            y: result[3:2] = 3;
            default: result[3:2] = 0;
        endcase
        result[1] = x inside {y, 4'b1?0?};
        result[0] = x ==? 4'b1?0?;
    end
endmodule
