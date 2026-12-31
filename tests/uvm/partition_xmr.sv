module xmr_leaf(input bit clk, a, b, input bit [128:0] d, output wire q);
    logic [128:0] state = '0;
    wire [128:0] mixed = state ^ d;
    always @(posedge clk)
        if (a && b) state <= d;
    assign q = (a || b) ? mixed[128] : 1'b0;
    wire active = a && b;
    wire parity = a ^ b;
    logic decoded;
    always_comb begin
        case ({a,b})
            2'b00: decoded = 0;
            2'b10: decoded = 0;
            default: decoded = 1;
        endcase
    end
endmodule

module xmr_outer(input bit clk, a, b, input bit [128:0] d, output wire q);
    xmr_leaf u(.*);
endmodule

module partition_xmr;
    bit clk, a, b;
    bit [128:0] d;
    wire q;
    xmr_outer dut(.*);
    wire mirror;
    assign mirror = dut.u.mixed[128];
    assert property (@(posedge clk) (a && b) |-> (dut.u.state[128] == 0))
        else $fatal(1, "XMR must sample before the clocked RTL update");
    bit saw_edge;
    initial begin
        @(posedge dut.u.state[128]);
        saw_edge = 1;
    end
    initial begin
        d = {1'b1,128'h35};
        #1 a = 1;
        #1 clk = 1;
        #1 clk = 0;
        b = 1;
        #1 clk = 1;
        #1;
        if (!saw_edge || dut.u.state !== d || $root.partition_xmr.dut.u.mixed !== 0 ||
            dut.a !== a || dut.q !== q || !dut.u.active || dut.u.parity || !dut.u.decoded)
            $fatal(1, "nested XMR read");
        if ($test$plusargs("BAD_XMR")) dut.u.state = 'x;
        dut.u.state = 129'h56;
        if (dut.u.state !== 129'h56) $fatal(1, "immediate XMR");
        dut.u.state[7:4] = 4'hb;
        #1;
        if (dut.u.state !== 129'hb6 || !q || !mirror || dut.u.mixed[7:0] !== 8'h83) $fatal(1, "XMR slice");
        clk = 0;
        #1 clk = 1;
        #1;
        if (dut.u.state !== d || q) $fatal(1, "RTL update after XMR");
        clk = 0;
        a = 0;
        b = 0;
        d = 0;
        #1 clk = 1;
        #1;
        // The default stimulus omits 01. Optionally expose it first to
        // combinational expressions, then also to the clocked decision.
        if ($test$plusargs("COVER_01")) begin
            clk = 0;
            b = 1;
            #1;
            if ($test$plusargs("SAMPLE_01")) clk = 1;
            #1;
        end
        $display("G4 XMR ok");
        $finish;
    end
endmodule
