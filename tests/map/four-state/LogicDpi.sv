module logic_dpi_tb;
    import "DPI-C" function logic translate_bit(
        input logic v, output logic next_bit, inout logic carry);
    import "DPI-C" function int translate_words(
        input logic [129:0] src, output logic [129:0] dst, inout logic [64:0] scratch,
        input bit [32:0] enables, output bit [32:0] back);
    import "DPI-C" function void translate_slices(
        input integer data, output integer result, input logic [0:0] s,
        output logic [0:0] flag, input bit [0:0] b, inout logic carry,
        output logic signed [3:0] extended, output logic [3:0] flattened);
    logic clk;
    logic [3:0] d;
    wire [3:0] q, registered, direct, stored;
    NbaPass dut(.*);

    task automatic exercise(input logic v, input logic [129:0] payload);
        logic next_bit, carry, result;
        logic [129:0] dst;
        logic [64:0] scratch;
        bit [32:0] back;
        logic [0:39] fields;
        logic [6:0] extended;
        bit [3:0] flattened;
        int start;
        int code;
        carry = v;
        scratch = payload[96:32];
        result = translate_bit(v, next_bit, carry);
        code = translate_words(payload, dst, scratch, 33'h1_a55a_1234, back);
        fields = '1;
        fields[38] = v;
        start = 2 + (code & 1);
        translate_slices(payload[35:4], fields[start +: 32], v, fields[36:36],
                         v, fields[38], extended, flattened);
        $display("DPI %0b %0b %0b", {1'b1, fields}, {1'b1, extended}, {1'b1, flattened});
        d = {result, carry, next_bit, dst[64]};
        #1 clk = 1;
        #1 $display("DPI %0b %0b %0b %0b %0b %0d",
                    {1'b1, d}, {1'b1, q, registered}, {1'b1, dst},
                    {1'b1, scratch}, {1'b1, back}, code);
        clk = 0;
        #1;
    endtask

    initial begin
        clk = 0;
        d = 0;
        #1;
        exercise(1'b0, '0);
        exercise(1'b1, '1);
        exercise(1'bx, 'x);
        exercise(1'bz, 'z);
        exercise(1'bx, 130'hz_x01z_1234_5678_90ab_cdef_0123_4567_xz01);
        exercise(1'bz, 130'h2_3456_789a_bcde_f001_2345_6789_abcd_ef00);
        $display("LOGIC DPI DONE");
        $finish;
    end
endmodule
