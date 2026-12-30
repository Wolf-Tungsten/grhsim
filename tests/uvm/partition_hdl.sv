module storage(input bit clk, input bit [7:0] d, output logic [7:0] q);
    logic [7:0] state;
    always @(posedge clk) state <= d;
    assign q = state;
endmodule

module partition_hdl;
    import uvm_pkg::*;
    bit clk;
    bit [7:0] d;
    logic [7:0] q;
    storage dut(.*);
    initial begin
        uvm_hdl_data_t value;
        d = 8'h25;
        #1 clk = 1;
        #1;
        if (q !== 8'h25 || !uvm_hdl_check_path("partition_hdl.dut.state") ||
            uvm_hdl_check_path("partition_hdl.dut.q")) $fatal(1, "visibility");
        if (!uvm_hdl_read("$root.partition_hdl.dut.state", value) || value !== 8'h25)
            $fatal(1, "frontdoor to backdoor");
        if (uvm_hdl_deposit("partition_hdl.dut.state", 'x)) $fatal(1, "X deposit");
        if (!uvm_hdl_deposit("partition_hdl.dut.state", 'ha7)) $fatal(1, "deposit");
        #1;
        if (q !== 8'ha7 || dut.state !== q || !uvm_hdl_read("partition_hdl.dut.state", value) || value !== 8'ha7)
            $fatal(1, "backdoor to output");
        dut.state[0] = 0;
        if (!uvm_hdl_read("partition_hdl.dut.state", value) || value !== 8'ha6)
            $fatal(1, "XMR and UVM HDL must share state");
        clk = 0;
        #1 clk = 1;
        #1;
        if (q !== 8'h25) $fatal(1, "deposit is not force");
        $display("G4 backdoor ok");
        $finish;
    end
endmodule
