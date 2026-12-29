module power_tb;
    logic clk;
    logic [1:0] addr;
    logic [31:0] data;
    wire [63:0] words, row_lo, row_hi, wide_lo, wide_hi;
    wire [1:0] row_top, wide_top;
    wire [31:0] fixed_values;
    wire [23:0] nets;
    PowerAlignment dut(.*);
    wire [23:0] copy_nets;
    assign copy_nets = nets;

    reg [31:0] legacy;
    bit sampled;
    logic [31:0] modern;
    logic [129:0] mem [0:3];
    logic [129:0] wide;
    logic [7:0] declared = 8'b01xz10zx;
    logic [7:0] assigned, all_x, all_z;
    wire [7:0] literal, high_z, undriven;
    logic [7:0] driven;
    assign literal = 8'b10zx01xz;
    assign driven = 8'b01xz10zx;
    assign high_z = 'z;

    task automatic update(input logic [31:0] value);
        data = value;
        #1 clk = 1;
        legacy = value;
        modern = value;
        mem[addr] = {value[1:0], {4{value}}};
        wide = {value[31:30], {4{value}}};
        declared = value[15:8];
        assigned = value[7:0];
        all_x = value[31:24];
        all_z = value[23:16];
        #1 clk = 0;
        #1;
        $display("POWER write %0b %0b",
                 {1'b1, words, row_top, row_hi, row_lo, wide_top, wide_hi, wide_lo, fixed_values, nets},
                 {1'b1, legacy, modern, mem[addr], wide, all_x, all_z, declared, assigned,
                  literal, driven, high_z});
        if (words !== {value, value} || fixed_values !== value ||
            {row_top, row_hi, row_lo} !== {value[1:0], {4{value}}} ||
            {wide_top, wide_hi, wide_lo} !== {value[31:30], {4{value}}} ||
            legacy !== value || modern !== value || mem[addr] !== {value[1:0], {4{value}}} ||
            wide !== {value[31:30], {4{value}}} || {all_x, all_z, declared, assigned} !== value)
            $fatal(1, "runtime data lost");
    endtask

    initial begin
        clk = 0;
        addr = 2;
        data = 0;
        assigned = 8'b10zx01xz;
        all_x = 'x;
        all_z = 'z;
        wide = 130'hx_zx01_89xz_fedc_001x_xz01_89zx_fedc_001z;
        mem[1] = 130'h3_0123_4567_89ab_cdef_fedc_ba98_7654_3210;
        mem[2] = 130'hz_xz01_23zx_fedc_zx01_zx89_0123_4567_xz89;
        // Prefix each vector with one to keep leading zeros in %0b output.
        #0;
        $display("POWER inactive %0b %0b", {1'b1, legacy, modern},
                 {1'b1, all_x, all_z, declared, assigned, wide, mem[2]});
        $display("POWER first-words %0b %0b", {1'b1, words}, {1'b1, legacy, modern});
        $display("POWER first-explicit %0b %0b",
                 {1'b1, fixed_values, wide_top, wide_hi, wide_lo, row_top, row_hi, row_lo},
                 {1'b1, all_x, all_z, declared, assigned, wide, mem[2]});
        $display("POWER first-nets %0b %0b", {1'b1, copy_nets}, {1'b1, literal, driven, high_z});
        // Also sample after the first testbench NBA, before the residual-X pass.
        sampled <= 1;
        @(posedge sampled);
        if ($time != 0) $fatal(1, "missed time-zero sample");
        $display("POWER zero-words %0b %0b", {1'b1, words}, {1'b1, legacy, modern});
        $display("POWER zero-explicit %0b %0b",
                 {1'b1, fixed_values, wide_top, wide_hi, wide_lo, row_top, row_hi, row_lo},
                 {1'b1, all_x, all_z, declared, assigned, wide, mem[2]});
        #1;
        $display("POWER words %0b %0b", {1'b1, words}, {1'b1, legacy, modern});
        $display("POWER explicit %0b %0b", {1'b1, fixed_values},
                 {1'b1, all_x, all_z, declared, assigned});
        $display("POWER wide %0b %0b", {1'b1, wide_top, wide_hi, wide_lo}, {1'b1, wide});
        $display("POWER nets %0b %0b", {1'b1, nets}, {1'b1, literal, driven, high_z});
        if (undriven !== 8'hzz) $fatal(1, "undriven testbench net changed");
        for (int i = 0; i < 4; i++) begin
            addr = i;
            #1;
            $display("POWER row%0d %0b %0b", i, {1'b1, row_top, row_hi, row_lo}, {1'b1, mem[i]});
        end
        addr = 2;
        update(32'h5aa5a55a);
        update('x);
        update('z);
        update(32'hxz01zx10);
        update('0);
        $display("POWER DONE");
        $finish;
    end
endmodule
