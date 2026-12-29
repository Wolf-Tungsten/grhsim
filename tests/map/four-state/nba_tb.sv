module nba_tb;
    logic [3:0] d;
    logic clk;
    logic untouched;
    wire [3:0] q, registered, copy, direct, stored;
    assign copy = q;
    NbaPass dut(.*);

    task automatic exercise(input logic [3:0] start, middle, last);
        d = start;
        #1;
        d <= middle;
        d <= last;
        #1 $display("NBA %0b %0b", {1'b1, d}, {1'b1, q});
    endtask

    initial begin
        clk = 0;
        d = 4'b01zx;
        #0 $display("REGION first %0b", {1'b1, q, copy, direct});
        d = 4'bzx01;
        #0 $display("REGION zero %0b", {1'b1, q, copy, direct});
        // Drive after the residual-X fill so the old register value is
        // identical across randomization modes.
        #1 d = 4'bzx01;
        #1 clk = 1;
        #1 clk = 0;
        #1;
        d = 4'b10xz;
        clk = 1;
        #0 $display("REGION edge %0b", {1'b1, q, copy, direct, registered, stored});
        #1 $display("REGION after %0b", {1'b1, q, copy, direct, registered, stored});
        clk = 0;
        // The last write returns to the committed value, including X/Z.
        exercise('0, '1, '0);
        exercise('1, '0, '1);
        exercise('x, 'z, 'x);
        exercise('z, 'x, 'z);
        exercise(4'b01xz, 4'bzx10, 4'b01xz);
        // A different final value and a duplicate must also settle correctly.
        exercise('0, '1, 'x);
        exercise('1, 'z, 'z);
        d = 4'b10zx;
        #1;
        d <= '0;
        d <= '1;
        d <= 4'b10zx;
        #1 $display("NBA %0b %0b", {1'b1, d}, {1'b1, q});
        // Confirm that the seeded run actually took the time-zero fill path.
        $display("NBA INIT %0d", !$isunknown(untouched));
        $display("NBA DONE");
        $finish;
    end
endmodule
