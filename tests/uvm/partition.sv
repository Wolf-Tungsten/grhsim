// Deliberately colocate the testbench, hierarchy and parameterized RTL.
module sampled_word #(parameter int WIDTH = 1, parameter int MASK = 0) (
    input bit clk,
    input bit signed [WIDTH-1:0] data,
    output logic [WIDTH-1:0] result
);
    always_ff @(posedge clk) result <= data ^ WIDTH'(MASK);
endmodule

module inner_tb(input bit clk, input bit [7:0] data, output logic [7:0] result);
    for (genvar i = 0; i < 1; i++) begin : active_lane
        sampled_word #(.WIDTH(8), .MASK('h5a)) dut(clk, data, result);
    end
endmodule

interface probe_if;
    bit value;
endinterface

module partition #(parameter int W = 16);
    probe_if signals();
    bit clk;
    bit [7:0] data;
    bit [W-1:0] payload;
    logic [7:0] result;
    logic [W-1:0] response;
    inner_tb bench(.*);
    sampled_word #(.WIDTH(W), .MASK('h1234)) dut(clk, payload, response);
    always #5 clk = ~clk;
    initial begin
        data = 8'ha0;
        payload = 'hff00;
        #6;
        if (result !== 8'hfa || response !== 'hed34) $fatal(1, "first sample");
        if (bench.active_lane[0].dut.result !== result || dut.result !== response)
            $fatal(1, "XMR instance isolation");
        data = 8'h5a;
        payload = 'h1234;
        #10;
        if (result !== 0 || response !== 0) $fatal(1, "second sample");
        if (!$test$plusargs("PARTITION")) $fatal(1, "missing runtime arguments");
        $display("G4 partition %0d %0d %0d", $time, $bits(result), $bits(response));
        $finish;
    end
endmodule
