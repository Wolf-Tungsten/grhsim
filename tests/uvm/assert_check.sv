module assert_check;
    bit clk, req, ack;
    int checks;
    always #5 clk = ~clk;
    always @(posedge clk) begin
        ack <= req && !$test$plusargs("BAD_ACK");
        req <= 0;
    end
    assert property (@(posedge clk) req |=> ack);
    assert property (@(posedge clk) req |-> !ack) checks++;
    initial begin
        #1 req = 1;
        #15;
        if (checks != 2) $fatal(1, "assertion count %0d", checks);
        $display("G4 checks %0d", checks);
        $finish;
    end
endmodule
