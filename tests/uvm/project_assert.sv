module project_assert;
    bit clk, req, ack, reset = 1;
    int cycles;
    always #5 clk = ~clk;
    always @(posedge clk) begin
        cycles++;
        ack <= req;
        req <= 0;
    end
    assert property (@(posedge clk) disable iff (reset) $rose(ack) |-> $past(req));
    assert property (@(posedge clk) disable iff (reset) $fell(req) |-> ack);
    assert property (@(posedge clk) disable iff (reset) req |=> $changed(ack));
    assert property (@(posedge clk) disable iff (reset) $stable(ack) |-> !$rose(ack));
    initial begin
        #10 reset = 0;
        req = 1;
        #10;
        if ($test$plusargs("BAD")) ack = 0;
        #20;
        if (cycles != 4) $fatal(1, "clock count");
        $display("G4 sampled ok");
        $finish;
    end
endmodule
