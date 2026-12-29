module nba_tb;
    logic drive, loopback;
    wire [3:0] q, direct, stored, registered;
    // q is a passthrough. Each bit feeds the next bit of this same port.
`ifdef OSCILLATE
    NbaPass dut(.d({3'b0, loopback ? ~q[0] : drive}), .clk(1'b0), .*);
`else
    NbaPass dut(.d({q[2:0], drive}), .clk(1'b0), .*);
`endif
    task automatic show(input logic value);
        drive = value;
        #0 $display("CHAIN %0b", {1'b1, drive, q, direct});
        #1;
    endtask
    initial begin
        loopback = 0;
        show(1'b0);
        loopback = 1;
        show(1'b1);
        show(1'bx);
        show(1'bz);
        show(1'b0);
        $display("CHAIN DONE");
        $finish;
    end
endmodule
