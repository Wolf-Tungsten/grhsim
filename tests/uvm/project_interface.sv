interface port_if(input bit clk);
    int state;
    task automatic drive(input int v, output logic [31:0] value);
        @(posedge clk);
        state = v;
        value = {16'hxxxx, v[15:0]};
    endtask
endinterface

module project_interface;
    bit fast, slow;
    logic first, second;
    assign second = first;
    assign first = fast;
    always #2 fast = !fast;
    always #3 slow = !slow;
    port_if a(fast), b(slow);
    virtual port_if handle;
    int edges;
    always @(posedge second) edges++;
    initial begin
        logic [15:0] answer;
        handle = b;
        handle.drive(7, answer);
        if ($time != 3 || a.state != 0 || b.state != 7 || answer !== 16'd7) $fatal(1, "first call");
        handle = a;
        handle.drive(8, answer);
        if ($time != 6 || a.state != 8 || b.state != 7 || answer !== 16'd8) $fatal(1, "second call");
        #1;
        if (edges != 2) $fatal(1, "wiring");
        $display("G4 interfaces %0d %0d %0d", a.state, b.state, edges);
        $finish;
    end
endmodule
