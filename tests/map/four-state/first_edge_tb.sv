module nba_tb;
    logic [3:0] d;
`ifdef STATIC_CLOCK
    logic clk = 1;
`else
    logic clk;
`endif
    wire [3:0] q, registered, direct, stored;
    NbaPass dut(.*);

    initial begin
        d = 4'b10zx;
        clk = 1;
        #0 $display("EDGE start %0b", {1'b1, q, direct, registered, stored});
        #1 $display("EDGE settled %0b", {1'b1, q, direct, registered, stored});
        clk = 0;
        #1;
        d = 4'b11zx;
        clk = 1;
        #0 $display("EDGE before %0b", {1'b1, q, direct, registered, stored});
        #1 $display("EDGE after %0b", {1'b1, q, direct, registered, stored});
        $finish;
    end
endmodule
