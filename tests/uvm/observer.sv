// Passive probe for Antmicro's unmodified example. Capture request values
// independently of the two monitors and the scoreboard, before replay.
module observe_sig(input logic clk, reset, sig);
    import uvm_pkg::*;
    import sig_pkg::*;
    class phase_probe extends uvm_phase_cb;
        virtual function void phase_state_change(uvm_phase phase, uvm_phase_state_change change);
            string name = phase.get_name();
            if (phase.get_state() == UVM_PHASE_STARTED) begin
                case (name)
                    "build", "connect", "end_of_elaboration", "start_of_simulation",
                    "run", "extract", "check", "report", "final":
                        $display("G4 phase %s %0d", name, $time);
                    default: ;
                endcase
            end
        endfunction
    endclass
    sig_model_test test_h;
    sig_seq_item previous;

    initial begin
        uvm_root root;
        phase_probe probe_cb;
        root = uvm_root::get();
        probe_cb = new;
        uvm_phase_cb_pool::add(null, probe_cb);
        #2;
        if (!$cast(test_h, root.get_child("uvm_test_top")))
            $fatal(1, "test component missing");
        $display("G4 env %s %s %s %s", test_h.env.get_full_name(),
                 test_h.env.sig_agnt_d.driver.get_full_name(),
                 test_h.env.sig_agnt_m.monitor.get_full_name(),
                 test_h.env.sig_scb.get_full_name());
        forever begin
            sig_seq_item item;
            @(negedge clk);
            item = test_h.env.sig_agnt_d.driver.req;
            if (item != null && item != previous) begin
                $display("G4 request %0d %0d", $time, item.sig_length);
                previous = item;
            end
            $display("G4 bus %0d %0d %0d", $time, reset, sig);
        end
    end
endmodule

bind tbench_top observe_sig probe(clk, reset, intf.sig);
