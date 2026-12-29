module hdl_access;
    import uvm_pkg::*;
    logic [15:0] state;
`ifndef UVM_NO_DPI
    import "DPI-C" function int g4_exchange(input string label, input int delta,
                                           inout int value, output string reply);
    import "DPI-C" function void missing_g4_symbol();
    import "DPI-C" function longint unsigned probe_constant();
    import "DPI-C" function byte probe_stack(input byte small_value, input shortint unsigned medium_value,
        input int delta, input longint unsigned wide, input string label, input bit flag,
        input shortint negative, input int unsigned number, output longint unsigned result);
`endif
    initial begin
        uvm_hdl_data_t data;
`ifndef UVM_NO_DPI
        int count;
        string reply;
        longint unsigned result;
        if ($test$plusargs("MISSING_LIB")) missing_g4_symbol();
        count = 44;
        if (!g4_exchange("probe", -2, count, reply) || count != 42 || reply != "accepted")
            $fatal(1, "DPI transfer");
        if (probe_constant() !== 64'h8123456789abcdef)
            $fatal(1, "DPI zero arguments");
        if (probe_stack(-7, 65530, -12, probe_constant(), "stack", 1, -300, 32'd4000000000, result) != -42 ||
            result !== (64'h8123456789abcdef ^ 32'd4000000000))
            $fatal(1, "DPI stack arguments");
`endif
        state = 16'hca5e;
        if (!uvm_hdl_check_path("hdl_access.state")) $fatal(1, "HDL path");
        if (uvm_hdl_check_path("hdl_access.missing") ||
            uvm_hdl_read("hdl_access.missing", data) ||
            uvm_hdl_deposit("hdl_access.missing", 0)) $fatal(1, "bad path");
        if (!uvm_hdl_read("hdl_access.state", data) || data !== 16'hca5e)
            $fatal(1, "HDL read");
        if (!uvm_hdl_deposit("hdl_access.state", 16'h12xz) || state !== 16'h12xz ||
            !uvm_hdl_read("hdl_access.state", data) || data[15:0] !== state)
            $fatal(1, "HDL deposit");
        if (!uvm_is_match("foo*", "foobar") || uvm_is_match("foo*", "bar"))
            $fatal(1, "DPI regex");
        $display("G4 hdl ok");
        $finish;
    end
endmodule
