module ArgBits(input logic trigger, output wire observed, output logic [7:0] bits,
               output logic [7:0] optionalValue, output logic present);
    assign observed = trigger;
    initial begin
        if (!$value$plusargs("bits=%h", bits)) bits = 8'b10xz_0101;
        void'($value$plusargs("optional=%d", optionalValue));
        present = $test$plusargs("bits=");
    end
endmodule
