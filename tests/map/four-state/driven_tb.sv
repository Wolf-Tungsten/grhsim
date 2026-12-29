module driven_wrap(input logic update, output logic [7:0] link, output logic [15:0] routed);
    logic [15:0] part;
    logic [0:15] ascending;
    logic [7:0] rows [0:2];
    logic [15:0] nested [2:1][0:1];
    logic [7:0] complete, whole_range;
    logic [1:0][7:0] packed_rows;

    Driven dut(.update(update), .slice(part[7:0]), .ascending(ascending[4 +: 8]),
               .row(rows[0]), .nested(nested[1][1][11:4]), .direct(link), .indirect(routed[7:0]),
               .complete(complete), .whole_range(whole_range[7:0]), .packed_row(packed_rows[0]));
    initial begin
        #1;
        $display("DRV local %0b %0b %0b %0b %0b %0b %0b",
                 {1'b1, part}, {1'b1, ascending}, {1'b1, rows[0]}, {1'b1, rows[1]},
                 {1'b1, rows[2]}, {1'b1, nested[1][1]}, {1'b1, nested[2][1]});
        $display("DRV full %0b %0b %0b", {1'b1, complete}, {1'b1, whole_range}, {1'b1, packed_rows});
    end
endmodule

module driven_tb;
    logic update = 0;
    logic [7:0] link;
    logic [15:0] routed;
    logic [129:0] wide = '1;
    logic [31:0] word = 32'hdeadbeef;
    int transient_count = 0;
    driven_wrap wrapper(.*);

    always @(link) begin
        if ($time == 0 && !$isunknown(link[5])) transient_count++;
    end
    initial begin
        #2;
        $display("DRV alias %0b %0b %0d", {1'b1, link}, {1'b1, routed}, transient_count);
        update = 1;
        #1;
        $display("DRV known %0b %0b", {1'b1, link}, {1'b1, routed});
        update = 0;
        #1;
        $display("DRV again %0b %0b", {1'b1, link}, {1'b1, routed});
        wide[67:60] = 8'b10xz01zx;
        word[5] = 1'bz;
        $display("DRV write %0b %0b", {1'b1, wide}, {1'b1, word});
        $display("DRV DONE");
        $finish;
    end
endmodule
