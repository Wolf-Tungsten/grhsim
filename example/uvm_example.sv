`include "uvm_macros.svh"

module uvm_example;
    import uvm_pkg::*;

    bit [7:0] a, b;
    logic [7:0] sum;
    Adder dut (.a(a), .b(b), .sum(sum));

    class adder_test extends uvm_test;
        `uvm_component_utils(adder_test)

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        task check_sum(bit [7:0] lhs, bit [7:0] rhs);
            bit [7:0] expected;
            expected = lhs + rhs;
            a = lhs;
            b = rhs;
            #1;
            if (sum !== expected)
                `uvm_fatal("ADD", $sformatf("expected %0d, got %0d", expected, sum))
            `uvm_info("ADD", $sformatf("%0d + %0d = %0d", lhs, rhs, sum), UVM_LOW)
        endtask

        virtual task run_phase(uvm_phase phase);
            phase.raise_objection(this);
            check_sum(2, 3);
            check_sum(250, 10);
            phase.drop_objection(this);
        endtask
    endclass

    initial run_test("adder_test");
endmodule
