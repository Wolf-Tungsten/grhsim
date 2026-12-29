// A transaction object with the unmodified Accellera uvm_object base.
module object_driver(input var bit clock, input var bit [7:0] total,
                     output bit reset, output bit [7:0] data, output bit mismatch);
    class transfer extends uvm_pkg::uvm_object;
        bit [7:0] payload;
        bit [7:0] expected;

        function new(string name, bit [7:0] value, bit [7:0] result);
            super.new(name);
            payload = value;
            expected = result;
        endfunction

        virtual task drive();
            reset = 0;
            data = payload;
            @(posedge clock);
            @(negedge clock);
            if (total != expected) mismatch = 1;
        endtask
    endclass

    initial begin
        automatic transfer item;
        reset = 1;
        data = 0;
        mismatch = 0;
        @(negedge clock);
        item = new("first", 3, 3);
        item.drive();
        item = new("second", 7, 10);
        item.drive();
        item = new("wrap", 250, 4);
        item.drive();
    end
endmodule
