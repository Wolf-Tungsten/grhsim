module project_driver;
    bit clk;
    wire link;
    assign link = clk;
`ifdef MULTIPLE
    assign link = 1'b1;
`elsif DELAYED
    wire delayed;
    assign #1 delayed = clk;
`else
    wire random_value;
    assign random_value = $urandom;
`endif
    initial #1 $finish;
endmodule
