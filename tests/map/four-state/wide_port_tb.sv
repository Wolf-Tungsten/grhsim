module wide_port_tb;
    logic [0:129] a;
    logic signed [64:0] s;
    logic [127:0] b;
    logic clk;
    wire [129:0] echo;
    wire signed [64:0] mirror;
    wire [127:0] stored;
    wire tag;
    wire [16:0] picks;
    wire [4:19] patch;
    wire [4:19] links, edit;
    wire [23:0] reads;
    wire [19:4] reverse_edit;
    wire [11:-4] signed_edit;
    wire [15:0] wide_edit;
    wire saved;
    wire [31:0] rows;
    wire [15:0] fields;
    wire [11:0] biased;
    wire [63:0] patches;
    WidePort dut(.b(b), .*);

    task automatic sample;
        #0 $display("WIDE drive %0b", {1'b1, tag, echo, mirror, picks, links, reads, biased, fields});
        clk = 1;
        #0 $display("WIDE before %0b", {1'b1, links, patches, saved, rows});
        #1 $display("WIDE edge %0b", {1'b1, tag, echo, mirror, stored, patch, edit,
                                     reverse_edit, signed_edit, wide_edit, patches, saved, rows});
        clk = 0;
        #1;
    endtask

    initial begin
        clk = 0;
        a = 130'h312345678012345678abcdef001234567;
        s = 65'h123456789abcdef01;
        b = 128'h55550000aaaa0000_0000ffff12345678;
        sample();
        a[1] = 1'bx;
        sample();
        a[0] = 1'bz;
        sample();
        a[2] = 1'bx;
        a[65] = 1'bz;
        a[66] = 1'bx;
        a[129] = 1'bz;
        s[64] = 1'bz;
        s[0] = 1'bx;
        b = {32'hzzzzxxxx, 64'h1, 32'hxxxxzzzz};
        sample();
        a = 'x;
        s = 'x;
        b = 'x;
        sample();
        a = 'z;
        s = 'z;
        b = 'z;
        sample();
        a = '0;
        s = '0;
        b = '0;
        sample();
        s[64] = 1'bz;
        sample();
        b[127] = 1;
        b[3:0] = 4'hf;
        a = 130'h13abc56789abcdef0_0000ffffaaaa55aa;
        sample();
        s[4:0] = 4;
        a[4:7] = 4'b10zx;
        sample();
        s[4:0] = 16;
        sample();
        s[4:0] = 5'b0z001;
        a[4:7] = 4'b0110;
        sample();
        s[4:0] = 5'b01x10;
        sample();
        for (int i = 0; i < 32; i++) begin
            s[31:0] = i;
            a[4:7] = i[0] ? 4'b10zx : 4'b0110;
            a[8:11] = i[3:0];
            sample();
        end
        s[31:0] = '1;
        a[4:7] = '0;
        sample();
        s[31:0] = 32'h80000001;
        a[4:7] = '1;
        sample();
        // Differentiate clipped register writes from RAM word updates
        // when the low end of the addressed window falls below bit zero.
        for (int j = 16; j <= 19; j++) begin
            s[31:0] = j;
            a[4:7] = j[0] ? 4'b1111 : 4'b0000;
            sample();
        end
        s[31:0] = 18;
        a[4:7] = '1;
        sample();
        s[31:0] = 19;
        a[4:7] = '0;
        sample();
        $display("WIDE DONE");
        $finish;
    end
endmodule
