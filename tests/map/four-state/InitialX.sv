module initial_x_tb;
    logic clk = 0;
    logic [7:0] untouched;
    logic [7:0] changed = 0;
    logic [7:0] driven;
    wire [7:0] mirror;
    logic [7:0] declared = 8'b01xz10zx;
    logic [7:0] active_value, inactive_value, edge_value, nba_value;
    logic [7:0] from_z, from_div, from_cond, from_wire, high_z;
    logic [7:0] mem [0:1];
    logic [7:0] partial = 8'h5a;
    wire [7:0] const_x;
    wire [7:0] undriven;
    assign const_x = 8'b10zx01xz;
    assign driven = 8'b10zx01xz;
    assign mirror = active_value;
    always @(untouched) begin
        if (!$isunknown(untouched)) begin
            changed = 'x;
            $display("IX wake %0t %0b", $time, {1'b1, changed});
        end
    end
    always @(posedge clk) begin
        edge_value = 8'b10zx01xz;
        $display("IX edge %0b", {1'b1, edge_value});
    end
    initial begin
        $display("IX start %0b %0b", {1'b1, untouched}, {1'b1, mem[1]});
        active_value = 8'b10zx01xz;
        nba_value <= 8'b10zx01xz;
        high_z = 'z;
        from_z = ~high_z;
        from_div = 8'd3 / 8'd0;
        from_cond = 1'bx ? 8'hff : 8'h00;
        mem[0] = 8'b10zx01xz;
        partial[3:0] = 4'b1xxz;
        $display("IX active %0b %0b %0b %0b", {1'b1, declared}, {1'b1, active_value},
                 {1'b1, mem[0]}, {1'b1, partial});
        $display("IX expr %0b %0b %0b %0b %0b", {1'b1, from_z}, {1'b1, from_div},
                 {1'b1, from_cond}, {1'b1, high_z}, {1'b1, 8'b10zx01xz});
        #0;
        $display("IX zero %0b %0b %0b", {1'b1, untouched}, {1'b1, driven}, {1'b1, mirror});
        inactive_value = 8'b10zx01xz;
        mem[1] = 8'b10zx01xz;
        from_wire = const_x;
        $display("IX inactive %0b %0b %0b %0b %0b", {1'b1, inactive_value}, {1'b1, mem[1]},
                 {1'b1, const_x}, {1'b1, from_wire}, {1'b1, undriven});
        clk = 1;
        #1;
        $display("IX changed %0b", {1'b1, changed});
        $display("IX one %0b %0b %0b", {1'b1, untouched}, {1'b1, driven}, {1'b1, mirror});
        $display("IX late %0b %0b %0b %0b %0b %0b %0b", {1'b1, declared}, {1'b1, active_value},
                 {1'b1, inactive_value}, {1'b1, edge_value}, {1'b1, nba_value},
                 {1'b1, mem[0]}, {1'b1, mem[1]});
        $display("IX late_expr %0b %0b %0b %0b %0b %0b", {1'b1, from_z}, {1'b1, from_div},
                 {1'b1, from_cond}, {1'b1, const_x}, {1'b1, from_wire}, {1'b1, partial});
        active_value = 8'b10zx01xz;
        from_z = ~high_z;
        mem[0] = 'x;
        clk = 0;
        #1 clk = 1;
        #1;
        $display("IX runtime %0b %0b %0b %0b", {1'b1, active_value}, {1'b1, from_z},
                 {1'b1, mem[0]}, {1'b1, edge_value});
        $display("IX DONE");
        $finish;
    end
endmodule
