module accumulator_tb(input var bit clock, input var bit [7:0] total,
                      output bit reset, output bit [7:0] data, output bit mismatch);
    task automatic send(input bit [7:0] value);
        @(negedge clock);
        reset = 0;
        data = value;
    endtask

    task automatic check(input bit [7:0] expected_before, input bit [7:0] expected_after);
        bit [7:0] sampled;
        @(posedge clock) sampled = total;
        @(negedge clock);
        if (sampled != expected_before) mismatch = 1;
        if (total != expected_after) mismatch = 1;
    endtask

    initial begin
        reset = 1;
        data = 0;
        send(3);
        send(7);
        send(250);
    end

    initial begin
        mismatch = 0;
        @(posedge clock);
        check(0, 3);
        check(3, 10);
        check(10, 4);
    end
endmodule
