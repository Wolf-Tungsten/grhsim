module lane_mix #(parameter int W = 8) (
    input logic [W-1:0] a [4:3],
    input logic [W-1:0] b [2:3],
    output logic [4*W-1:0] lanes
);
    initial if (W % 8 != 0) $fatal(1, $sformatf("invalid width %0d", W));
    assign lanes = {a[4], a[3], b[2], b[3]};
endmodule

module partition_array;
    bit [7:0] x, y, z;
    logic [31:0] lanes;
    lane_mix dut(.a('{x, y}), .b('{3: x, 2: z}), .lanes(lanes));
    initial begin
        x = 8'h12;
        y = 8'h34;
        z = 8'h56;
        #1;
        if (lanes !== 32'h12345612) $fatal(1, "lane order %h", lanes);
        x = 8'h78;
        #1;
        if (lanes !== 32'h78345678) $fatal(1, "lane update %h", lanes);
        $display("G4 lanes ok");
        $finish;
    end
endmodule
