`include "uvm_macros.svh"

module uvm_smoke;
    import uvm_pkg::*;
    int callbacks;
    bit background_started;
    bit objection_released;

    class smoke_test extends uvm_test;
        `uvm_component_utils(smoke_test)

        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction

        function void mark(int index, string label);
            if (++callbacks != index)
                $fatal(1, "unexpected phase %s at %0d", label, callbacks);
            $display("G4 phase %0d %s %0d", callbacks, label, $time);
        endfunction

        virtual function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (get_full_name() != "uvm_test_top" || get_type_name() != "smoke_test")
                $fatal(1, "wrong factory result");
            $display("G4 component %s %s", get_full_name(), get_type_name());
            mark(1, "build");
        endfunction

        virtual function void connect_phase(uvm_phase phase);
            mark(2, "connect");
        endfunction

        virtual function void end_of_elaboration_phase(uvm_phase phase);
            mark(3, "end_of_elaboration");
        endfunction

        virtual function void start_of_simulation_phase(uvm_phase phase);
            mark(4, "start_of_simulation");
        endfunction

        virtual task run_phase(uvm_phase phase);
            mark(5, "run");
            phase.raise_objection(this);
            $display("G4 raise %0d", $time);
            fork
                begin
                    background_started = 1;
                    #2;
                    if (objection_released) $fatal(1, "run process survived phase end");
                end
            join_none
            #1;
`ifdef GRHSIM_BAD_PHASE
            phase.missing_drop_objection(this);
`else
            if (!$test$plusargs("LEAK")) begin
                objection_released = 1;
                $display("G4 drop %0d", $time);
                phase.drop_objection(this);
            end
`endif
        endtask

        virtual function void extract_phase(uvm_phase phase);
            if (!objection_released || !background_started || $time != 1)
                $fatal(1, "extract before objection release");
            mark(6, "extract");
        endfunction

        virtual function void check_phase(uvm_phase phase);
            mark(7, "check");
        endfunction

        virtual function void report_phase(uvm_phase phase);
            mark(8, "report");
        endfunction

        virtual function void final_phase(uvm_phase phase);
            mark(9, "final");
        endfunction
    endclass

    initial begin
        uvm_root root;
        root = uvm_root::get();
        root.set_timeout(5);
        if ($test$plusargs("RETURN")) root.set_finish_on_completion(0);
        if ($test$plusargs("UNKNOWN")) run_test("no_such_test");
        else run_test("smoke_test");
        if (!$test$plusargs("RETURN")) begin
            #1;
            $fatal(1, "missing automatic finish");
        end
        if (callbacks != 9) $fatal(1, "unexpected return");
        $display("G4 returned %0d", $time);
        if ($test$plusargs("CANCEL")) begin
            #2;
            $display("G4 cancelled %0d", $time);
        end
        $finish;
    end
endmodule
