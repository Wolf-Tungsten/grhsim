module logic_host_tb;
    logic clk;
    logic [63:0] data;
    wire [63:0] low, high, extra;
    wire [2:0] flags;
    LogicHost dut(.*);
    task automatic submit(input logic [63:0] next);
        data = next;
        #1 clk = 1;
        #1 $display("HOST RTL %0b", {1'b1, flags, high, low, extra});
        clk = 0;
        #1;
    endtask
    initial begin
        data = 64'h3c21_z123_4567_1abx;
        clk = 1;
        #1 $display("HOST RTL %0b", {1'b1, flags, high, low, extra});
        clk = 0;
        data = 0;
        #1;
        submit('0);
        submit('1);
        submit('x);
        submit('z);
        submit(64'hzzxx_1234_5678_9abx);
        submit(64'hz123_4567_x9ab_cde0);
        submit(64'h0);
        $display("LOGIC HOST DONE");
        $finish;
    end
endmodule
