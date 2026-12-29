`include "uvm_macros.svh"
module ral;
    import uvm_pkg::*;
    bit [7:0] state;
    int accesses;
    class bus_op extends uvm_sequence_item;
        `uvm_object_utils(bus_op)
        uvm_reg_bus_op op;
        function new(string name = "bus_op");
            super.new(name);
        endfunction
    endclass
    class adapter extends uvm_reg_adapter;
        function new(string name = "adapter");
            super.new(name);
        endfunction
        function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
            bus_op tx = new;
            tx.op = rw;
            return tx;
        endfunction
        function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
            bus_op tx;
            if (!$cast(tx, bus_item)) $fatal(1, "adapter type");
            rw = tx.op;
        endfunction
    endclass
    class driver extends uvm_driver#(bus_op);
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        task run_phase(uvm_phase phase);
            forever begin
                seq_item_port.get_next_item(req);
                #1;
                if (req.op.addr != 'h14) $fatal(1, "wrong address");
                if (req.op.kind == UVM_WRITE) state = req.op.data[7:0];
                else req.op.data = state;
                accesses++;
                req.op.status = UVM_IS_OK;
                seq_item_port.item_done();
            end
        endtask
    endclass
    class direct extends uvm_reg_backdoor;
        function new(string name = "direct");
            super.new(name);
        endfunction
        task read(uvm_reg_item rw);
            do_pre_read(rw);
            rw.set_value(state);
            rw.set_status(UVM_IS_OK);
            do_post_read(rw);
        endtask
        task write(uvm_reg_item rw);
            do_pre_write(rw);
            state = rw.get_value();
            rw.set_status(UVM_IS_OK);
            do_post_write(rw);
        endtask
    endclass
    class control extends uvm_reg;
        uvm_reg_field data;
        function new(string name = "ctrl");
            super.new(name, 8, UVM_NO_COVERAGE);
        endfunction
        function void build();
            data = uvm_reg_field::type_id::create("data");
            data.configure(this, 8, 0, "RW", 0, 0, 1, 0, 1);
        endfunction
    endclass
    class bank extends uvm_reg_block;
        control ctrl;
        function new(string name = "bank");
            super.new(name, UVM_NO_COVERAGE);
        endfunction
        function void build();
            direct bd = new;
            ctrl = new;
            ctrl.configure(this);
            ctrl.build();
            ctrl.set_backdoor(bd);
            default_map = create_map("map", 'h10, 1, UVM_LITTLE_ENDIAN);
            default_map.add_reg(ctrl, 4, "RW");
            lock_model();
            reset();
        endfunction
    endclass
    class reg_test extends uvm_test;
        `uvm_component_utils(reg_test)
        driver drv;
        uvm_sequencer#(bus_op) sqr;
        adapter bridge;
        bank model;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            drv = new("drv", this);
            sqr = new("sqr", this);
            bridge = new;
            model = new;
            model.build();
        endfunction
        function void connect_phase(uvm_phase phase);
            drv.seq_item_port.connect(sqr.seq_item_export);
            model.default_map.set_sequencer(sqr, bridge);
            model.default_map.set_auto_predict(1);
        endfunction
        task run_phase(uvm_phase phase);
            uvm_status_e status;
            uvm_reg_data_t value;
            control c = model.ctrl;
            phase.raise_objection(this);
            c.write(status, 42, UVM_FRONTDOOR);
            if (status != UVM_IS_OK || state != 42 || c.get_mirrored_value() != 42)
                $fatal(1, "frontdoor write");
            $display("G4 write %0d %0d", $time, c.get_mirrored_value());
            c.set(55);
            if (!c.needs_update() || state != 42) $fatal(1, "desired");
            c.update(status, UVM_FRONTDOOR);
            if (status != UVM_IS_OK || state != 55 || c.needs_update()) $fatal(1, "update");
            c.read(status, value, UVM_FRONTDOOR);
            if (status != UVM_IS_OK || value != 55 || accesses != 3) $fatal(1, "read");
            $display("G4 read %0d %0d", $time, c.get_mirrored_value());
            c.write(status, 99, UVM_BACKDOOR);
            if (status != UVM_IS_OK || state != 99 || c.get_mirrored_value() != 99)
                $fatal(1, "backdoor write");
            state = 101;
            if ($test$plusargs("MISMATCH")) c.mirror(status, UVM_CHECK, UVM_BACKDOOR);
            else c.mirror(status, UVM_NO_CHECK, UVM_BACKDOOR);
            if (status != UVM_IS_OK || c.get_mirrored_value() != 101 || accesses != 3)
                $fatal(1, "mirror");
            $display("G4 mirror %0d %0d %0d", $time, c.get_mirrored_value(), accesses);
            phase.drop_objection(this);
        endtask
    endclass
    initial run_test("reg_test");
endmodule
