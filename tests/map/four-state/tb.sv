module tb_top;
    import "DPI-C" function int last_sample();
    import "DPI-C" function int project(input int word_data, input byte byte_data, input bit bit_data);

    logic clk, rst, en, gate_sel;
    logic [1:0] addr;
    logic [3:0] data;
    logic [63:0] result;
    logic [7:0] choices;
    logic [63:0] gates;
    logic [7:0] gate_bits;
    logic [7:0] signed_reads;
    logic [31:0] algebra;
    logic [63:0] boundary, shifts;
    logic [24:0] matches_out;
    logic [5:0] rises, falls;
    Alignment dut(.*);

    always @(posedge clk) rises <= rst ? 0 : rises + 1;
    always @(negedge clk) falls <= rst ? 0 : falls + 1;

    function automatic logic digit(input int n);
        case (n & 3)
            0: digit = 1'b0;
            1: digit = 1'b1;
            2: digit = 1'bx;
            3: digit = 1'bz;
        endcase
    endfunction

    task automatic sample(input int row);
        logic [3:0] cells [0:2];
        logic [3:0] marks, pairs;
        logic [1:0] zmatch, xmatch, member;
        logic [0:3] ascending;
        logic [1:0][3:0] banks;
        case (data[3:2]) inside
            2'b1?: member = 1;
            [2'd0:2'd1]: member = 2;
            data[1:0]: member = 3;
            default: member = 0;
        endcase
        casez (data[3:2])
            2'b10: zmatch = 1;
            2'bx?: zmatch = 2;
            2'b?1: zmatch = 3;
            default: zmatch = 0;
        endcase
        casex (data[3:2])
            2'b01: xmatch = 1;
            2'b1?: xmatch = 2;
            default: xmatch = 0;
        endcase
        cells[0] = 1;
        cells[1] = 2;
        cells[2] = 3;
        cells[addr] = data;
        cells[addr][0] = en;
        cells[addr][1 +: 2] = data[1:0];
        banks = 8'h53;
        banks[addr] = data;
        marks = 0;
        pairs = 0;
        marks[addr] = 1;
        pairs[addr +: 2] = 2'b11;
        ascending = data;
        // Check that disabling and re-enabling clears and restores both rails.
        if ((row == 512 || row == 514) &&
            (gates[63:56] !== 8'bzzzz0000 || gates[15:8] !== 8'bxxxx1111))
            $fatal(1, "enabled gate lost X/Z");
        if (row == 513 && (gates[63:56] !== 8'b0000zzzz || gates[15:8] !== 8'b0000xxxx))
            $fatal(1, "disabled gate retained stale bits");
        // Prefix each vector with a one so that %0b preserves leading zeroes.
        $display("OBS %0d %0b %0b %0b %0d %0d %0b", row, {1'b1, clk, en, addr, data},
                 {1'b1, result, choices},
                 {1'b1, rises, falls, en ? data : 4'b0101, en ? data : data,
                  data ? 4'b1010 : 4'b0101, data[addr], data[addr +: 2],
                  ascending[addr], banks, banks[addr], banks[addr +: 1],
                  marks, pairs, cells[addr], cells[0], cells[1], cells[2]},
                 last_sample(), project(data, data, data[0]),
                 {1'b1, gate_sel, gates, gate_bits, signed_reads, algebra, boundary, shifts,
                  matches_out, $unsigned($signed(data)) ==? 2'b1?, data ==? 2'b1?, $signed(data) ==? 2'sb1?,
                  data inside {2'b1?}, data !=? 4'bx10z, member, data[3:2] inside {data[1:0], 2'b1?},
                  data[3:2] inside {[2'd1:2'd2]}, zmatch, xmatch,
                  data[3:2] ==? data[1:0], data[3:2] !=? data[1:0]});
    endtask

    initial begin
        rst = 1;
        en = 0;
        clk = 0;
        addr = 0;
        data = 0;
        gate_sel = 0;
        #1 clk = 1;
        #1 clk = 0;
        #1 rst = 0;
        // Write every legal address before comparing. Power-up randomization
        // must not affect the trace of subsequent explicit X/Z propagation.
        en = 1;
        for (int i = 0; i < 3; i++) begin
            addr = i;
            data = i + 1;
            #1 clk = 1;
            #1 clk = 0;
        end
        for (int k = 0; k < 256; k++) begin
            // Each data bit sees every selector. The second sample flips
            // only the selector's bval, interchanging 0/Z and 1/X.
            int selection;
            selection = k ^ (k >> 2) ^ (k >> 4) ^ (k >> 6);
            gate_sel = digit(selection);
            data = {digit(k >> 6), digit(k >> 4), digit(k >> 2), digit(k)};
            en = digit(k >> 4);
            addr = {digit(k >> 6), digit(k >> 2)};
            #1 clk = digit(k);
            #1 sample(2*k);
            gate_sel = digit(selection ^ 3);
            clk = digit(k >> 2);
            #1 sample(2*k+1);
        end
        // Revisit all rows after unknown and out-of-bounds writes.
        clk = 0;
        en = 0;
        for (int j = 0; j < 4; j++) begin
            addr = j;
            gate_sel = j != 1;
            #1 sample(512+j);
        end
        // Change bval alone, including at the high end of the 64-bit result.
        data = 4'b1010;
        #1 sample(516);
        data = 4'b10xz;
        #1 sample(517);
        data = 4'bxzxz;
        #1 sample(518);
        data = 4'b1010;
        #1 sample(519);
        $display("DONE");
        $finish;
    end
endmodule
