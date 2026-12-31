module format_child(input bit clk);
    always @(posedge clk) $display("child scope %m");
endmodule

module format_rtl(input bit clk, input logic [7:0] d, output logic [7:0] q);
    format_child dut(.clk(clk));
    string label_text, pattern;
    always_comb label_text = $sformatf("data=%0d", d);
    always_comb pattern = d == 3 ? string'("dec=%0d") : string'("hex=%0h");
    always @(posedge clk) begin
        q <= #1 d;
        $display($sformatf("G4 value %0d %02h", d, d));
        $display("G4 nested %s", $sformatf("[%s]", $sformatf("%0d%%", d)));
        $display("G4 label %s", label_text);
        $display("G4 scope %s", $sformatf("%m %0d", d));
        $display("G4 dynamic %s", $sformatf(pattern, d));
        $display("G4 concat %s", {"<", label_text, ":", $sformatf("%0d", d), ">"});
        if (d == 42) $warning($sformatf("answer %0d", d));
    end
endmodule

module partition_format;
    bit clk;
    logic [7:0] d, q;
    format_rtl dut(.*);
    initial begin
        d = 3;
        #2 clk = 1;
        #2 clk = 0;
        d = 42;
        #2 clk = 1;
        #2;
        if (q !== 42) $fatal(1, "missing update");
        $finish;
    end
endmodule
