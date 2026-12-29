`include "uvm_macros.svh"

interface acc_bus;
    bit clk, reset, valid;
    bit [7:0] data, total;
    int tag;
endinterface

// SVVM binds this instance to the generated GRHSIM model. The reference
// simulator uses the equivalent synchronous RTL with the same ports.
module Accumulator(input bit clock, reset, input bit [7:0] data, output bit [7:0] total);
    always @(posedge clock) total <= reset ? 0 : total + data;
endmodule

module uvm_chain;
    import uvm_pkg::*;
    acc_bus bus();
    Accumulator dut(bus.clk, bus.reset, bus.data, bus.total);
    always #5 bus.clk = !bus.clk;

    int issued, driven, received, responses, compared;
    int planned;

    class operation extends uvm_sequence_item;
        `uvm_object_utils(operation)
        int tag;
        bit reset;
        bit [7:0] data, before_edge, total;
        function new(string name = "operation");
            super.new(name);
        endfunction
    endclass

    class stimulus extends uvm_sequence #(operation);
        `uvm_object_utils(stimulus)
        int lane;
        function new(string name = "stimulus");
            super.new(name);
        endfunction
        task body();
            for (int i = 0; i < 4; i++) begin
                operation tx, reply;
                tx = operation::type_id::create("tx");
                start_item(tx);
                tx.tag = lane * 4 + i;
                tx.reset = (i == 0);
                case (i)
                    0: tx.data = 0;
                    1: tx.data = 3 + lane;
                    2: tx.data = 7 + lane;
                    3: tx.data = 250;
                endcase
                issued++;
                finish_item(tx);
                get_response(reply);
                if (reply.tag != tx.tag || reply.get_sequence_id() != get_sequence_id())
                    `uvm_error("ROUTE", "misrouted reply")
                responses++;
            end
        endtask
    endclass

    class acc_driver extends uvm_driver #(operation);
        `uvm_component_utils(acc_driver)
        virtual acc_bus vif;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual acc_bus)::get(this, "", "bus", vif))
                `uvm_fatal("NO_BUS", "driver interface missing")
        endfunction
        task run_phase(uvm_phase phase);
            forever begin
                seq_item_port.get_next_item(req);
                #1;
                vif.reset = req.reset;
                vif.data = req.data;
                vif.tag = req.tag;
                vif.valid = 1;
                @(negedge vif.clk);
                driven++;
                rsp = new("reply");
                rsp.set_id_info(req);
                rsp.tag = req.tag;
                if ($test$plusargs("BAD_RESPONSE") && req.tag == 1) rsp.tag = 7;
                seq_item_port.item_done(rsp);
            end
        endtask
    endclass

    class acc_monitor extends uvm_monitor;
        `uvm_component_utils(acc_monitor)
        virtual acc_bus vif;
        uvm_analysis_port #(operation) samples;
        function new(string name, uvm_component parent);
            super.new(name, parent);
            samples = new("samples", this);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual acc_bus)::get(this, "", "bus", vif))
                `uvm_fatal("NO_BUS", "monitor interface missing")
        endfunction
        task run_phase(uvm_phase phase);
            forever begin
                operation sample;
                @(posedge vif.clk);
                if (!vif.valid) continue;
                sample = new("sample");
                sample.tag = vif.tag;
                sample.data = vif.data;
                sample.reset = vif.reset;
                sample.before_edge = vif.total;
                @(negedge vif.clk);
                sample.total = vif.total;
                received++;
                $display("G4 sample %0d %0d %0d %0d %0d %0d", $time, sample.tag,
                         sample.reset, sample.data, sample.before_edge, sample.total);
                if (received == 3 && $test$plusargs("DROP")) continue;
                samples.write(sample);
                if (received == 3 && $test$plusargs("DUP")) samples.write(sample);
            end
        endtask
    endclass

    class acc_scoreboard extends uvm_scoreboard;
        `uvm_component_utils(acc_scoreboard)
        uvm_analysis_imp #(operation, acc_scoreboard) input_port;
        bit [7:0] predicted, seen;
        function new(string name, uvm_component parent);
            super.new(name, parent);
            input_port = new("input_port", this);
        endfunction
        function void write(operation t);
            bit [7:0] expected;
            if (seen[t.tag]) begin
                `uvm_error("DUP", $sformatf("duplicate tag=%0d", t.tag))
                return;
            end
            seen[t.tag] = 1;
            if (compared != 0 && predicted != t.before_edge)
                `uvm_error("EARLY", $sformatf("wrong pre-edge tag=%0d", t.tag))
            predicted = t.reset ? 0 : predicted + t.data;
            expected = predicted;
            if (compared == 2 && $test$plusargs("CORRUPT")) expected++;
            if (expected != t.total)
                `uvm_error("MISMATCH", $sformatf("tag=%0d expected=%0d got=%0d", t.tag, expected, t.total))
            compared++;
        endfunction
        function void check_phase(uvm_phase phase);
            $display("G4 counts %0d %0d %0d %0d %0d %0d", planned, issued, driven,
                     received, responses, compared);
            if (planned == 0 || issued != planned || driven != planned || received != planned ||
                responses != planned || compared != planned || seen != ((1 << planned) - 1))
                `uvm_error("COUNT", "unmatched transactions")
        endfunction
    endclass

    class chain_test extends uvm_test;
        `uvm_component_utils(chain_test)
        uvm_sequencer #(operation) sqr;
        acc_driver drv;
        acc_monitor mon;
        acc_scoreboard sb;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            sqr = new("sqr", this);
            drv = acc_driver::type_id::create("drv", this);
            mon = acc_monitor::type_id::create("mon", this);
            sb = acc_scoreboard::type_id::create("sb", this);
        endfunction
        function void connect_phase(uvm_phase phase);
            drv.seq_item_port.connect(sqr.seq_item_export);
            mon.samples.connect(sb.input_port);
            $display("G4 tree %s %s %s %s", sqr.get_full_name(), drv.get_full_name(),
                     mon.get_full_name(), sb.get_full_name());
        endfunction
        task run_phase(uvm_phase phase);
            stimulus first, second;
            phase.raise_objection(this);
            first = new("first");
            planned = 4;
            if ($test$plusargs("DUAL")) begin
                second = new("second");
                second.lane = 1;
                planned = 8;
                fork
                    first.start(sqr);
                    second.start(sqr);
                join
            end else first.start(sqr);
            #1;
            phase.drop_objection(this);
        endtask
    endclass

    initial begin
        uvm_root root;
        root = uvm_root::get();
        root.set_timeout(200);
        if (!$test$plusargs("UNBOUND"))
            uvm_config_db#(virtual acc_bus)::set(null, "uvm_test_top.*", "bus", bus);
        run_test("chain_test");
    end
endmodule
