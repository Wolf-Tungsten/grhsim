module bus_dut(input wire [1023:0] x [2], input wire [1024:0] mask,
               output wire [1023:0] y [2], output wire [1024:0] z);
    assign y[0] = x[1] ^ mask[1023:0];
    assign y[1] = x[0];
    assign z = {mask[1024], x[0] ^ x[1]};
endmodule
module partition_bus;
    logic [1023:0] x [2];
    logic [1024:0] mask;
    wire [1023:0] y [2];
    wire [1024:0] z;
    bus_dut dut(.*);
    initial begin
        x[0] = {16{64'hdeadbeef12345678}};
        x[1] = {16{64'h89abcdef01234567}};
        mask = {1'b1, {16{64'h00ff55ffaa551234}}};
        for (int i=0; i<17; ++i) begin
            #1;
            if (y[0] !== (x[1] ^ mask[1023:0]) || y[1] !== x[0] || z !== {mask[1024], x[0]^x[1]})
                $fatal(1, "wide bus error %0d",i);
            mask = mask ^ (1025'b1 << (64*i));
        end
        #1;
        if (z[1024] !== 0) $fatal(1, "top bit lost");
        $display("G4 bus ok");
        $finish;
    end
endmodule
