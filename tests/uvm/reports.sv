`include "uvm_macros.svh"
module reports;
    import uvm_pkg::*;
    int order;
    class catcher extends uvm_report_catcher;
        int tag;
        function new(string name, int tag);
            super.new(name);
            this.tag = tag;
        endfunction
        virtual function action_e catch();
            if (get_id() == "HIDDEN") $fatal(1, "verbosity filter");
            if (get_id() == "CHANGE") begin
                order = order * 10 + tag;
                if (tag == 1) set_severity(UVM_WARNING);
                else if (get_severity() != UVM_WARNING) $fatal(1, "severity");
            end
            if (get_id() == "SUPPRESS") return CAUGHT;
            return THROW;
        endfunction
    endclass
    class report_test extends uvm_test;
        `uvm_component_utils(report_test)
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        task run_phase(uvm_phase phase);
            catcher one = new("one", 1);
            catcher two = new("two", 2);
            uvm_report_server server = uvm_report_server::get_server();
            int before_count = server.get_severity_count(UVM_WARNING);
            phase.raise_objection(this);
            uvm_report_cb::add(this, one);
            uvm_report_cb::add(this, two);
            set_report_verbosity_level(UVM_LOW);
            `uvm_info("HIDDEN", "filtered", UVM_HIGH)
            `uvm_error("CHANGE", "demoted")
            `uvm_error("SUPPRESS", "suppressed")
            if (order != 12 || server.get_severity_count(UVM_WARNING) != before_count + 1 ||
                server.get_severity_count(UVM_ERROR) != 0) $fatal(1, "callback order/count");
            $display("G4 callbacks %0d", order);
            if ($test$plusargs("QUIT")) begin
                server.set_max_quit_count(1);
                `uvm_error("LIMIT", "quit count")
                #1;
                $fatal(1, "did not exit");
            end
            phase.drop_objection(this);
        endtask
    endclass
    initial run_test("report_test");
endmodule
