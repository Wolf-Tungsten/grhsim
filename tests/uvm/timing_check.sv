interface timing_bus(input bit clk);
    logic [7:0] data;
    logic [7:0] result;
    clocking cb @(posedge clk);
        input #2 data;
        output #1 result;
    endclocking
endinterface

module timing_check;
    bit fast, slow;
    logic four;
    int rises, falls, edges_fast, edges_slow;
    timing_bus bus(fast);
    always #5 fast = ~fast;
    always #7 slow = ~slow;
    always @(posedge fast) edges_fast++;
    always @(posedge slow) edges_slow++;
    always @(posedge four) rises++;
    always @(negedge four) falls++;

    initial begin
        virtual timing_bus vif;
        vif = bus;
        vif.data = 10;
        vif.result = 0;
        #1;
        four = 0;
        #1;
        four = 1'bx;
        #1;
        four = 1;
        #1;
        four = 1'bz;
        vif.data = 20;
        @(posedge fast);
        vif.cb.result <= 32;
        #0;
        assert (vif.result == 0) else $fatal(1, "early drive");
        #2;
        assert (vif.cb.data == 10 && vif.result == 32) else $fatal(1, "skew");
        @(vif.cb);
        if ($time != 15 || vif.cb.data != 20) $fatal(1, "clocking event snapshot");
        #1;
        if ($test$plusargs("BAD_ASSERT")) assert (vif.cb.data == 10);
        assert (vif.cb.data == 20 && rises == 2 && falls == 2 &&
                edges_fast == 2 && edges_slow == 1 && $isunknown(four))
            else $fatal(1, "clock or X/Z transition %0d %0d %0d %0d", rises, falls, edges_fast, edges_slow);
        $display("G4 timing %0d %0d %0d %0d", $time, vif.cb.data, rises, falls);
        #250ps;
        if ($time != 16 || $realtime != 16.25) $fatal(1, "fractional time");
        #1step;
        if ($realtime < 16.2509 || $realtime > 16.2511) $fatal(1, "precision tick");
        #0.5;
        if ($time != 17) $fatal(1, "rounded time");
        $finish;
    end
endmodule
