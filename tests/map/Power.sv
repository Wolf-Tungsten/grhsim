module PowerBank(input logic clk, en, input logic [63:0] data, output logic [63:0] q);
    always @(posedge clk)
        if (en) q <= data;
endmodule

module Power(input logic clk, en, input logic [1:0] addr, input logic [63:0] data,
             output logic [63:0] a, b, low, high, output logic [1:0] tail,
             output logic [3:0] fixed_value, output logic [7:0] fill_x, fill_z,
             output logic [31:0] explicit_draw, stamp, sample);
    import "DPI-C" function int power_read(input int index);
    PowerBank first(clk, en, data, a);
    PowerBank second(clk, en, data, b);
    logic [129:0] mem [0:3];
    logic [31:0] mixed [1:0];
    initial begin
        mem[1] = 130'h123450000000000005678000000000000;
        mem[2] = 130'bxz;
        fixed_value = 4'b10xz;
        fill_x = 'x;
        fill_z = 'z;
        explicit_draw = $random;
        mixed[1] = $random;
        stamp = 0;
    end
    always @(posedge clk) begin
        if (en) begin
            mem[addr] <= {2'b11, data, data};
            mixed[addr[0]] <= data[31:0];
            fixed_value <= data[3:0];
            fill_x <= data[7:0];
            fill_z <= data[7:0];
            explicit_draw <= data[31:0];
        end
        stamp <= power_read(a[31:0]);
    end
    assign {tail, high, low} = mem[addr];
    assign sample = mixed[addr[0]];
endmodule
