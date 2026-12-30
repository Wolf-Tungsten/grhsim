module gate_pair(input wire a, b, output wire result, carry);
    xor (result, a, b);
    and (carry, a, b);
endmodule

module gate_tree(input wire [3:0] data, output wire result);
    wire left, right, shared_carry;
    gate_pair lo(data[0], data[1], left, shared_carry);
    gate_pair hi(data[2], data[3], right, shared_carry);
`ifdef READ_CARRY
    or (result, left, right, shared_carry);
`else
    wire #2 merged;
    or #3 (merged, left, right);
    assign #4 result = merged;
`endif
endmodule

module partition_gates;
    bit [3:0] data;
    wire result;
    gate_tree dut(.data(data), .result(result));
    initial begin
        for (int i = 0; i < 16; i++) begin
            data = i[3:0];
            #1;
            if (dut.left !== (^data[1:0])) $fatal(1, "internal wire XMR");
            if (result !== ((^data[1:0]) | (^data[3:2]))) $fatal(1, "gates %d", i);
        end
        $display("G4 gates ok");
        $finish;
    end
endmodule
