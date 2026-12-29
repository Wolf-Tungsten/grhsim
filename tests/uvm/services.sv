`include "uvm_macros.svh"
module services;
    import uvm_pkg::*;

    class packet extends uvm_object;
        bit [7:0] tag;
        bit [15:0] payload;
        `uvm_object_utils_begin(packet)
            `uvm_field_int(tag, UVM_ALL_ON)
            `uvm_field_int(payload, UVM_ALL_ON)
        `uvm_object_utils_end
        function new(string name = "packet");
            super.new(name);
        endfunction
    endclass

    class normal extends packet;
        `uvm_object_utils(normal)
        function new(string name = "normal");
            super.new(name);
        endfunction
    endclass

    class special extends packet;
        `uvm_object_utils(special)
        function new(string name = "special");
            super.new(name);
        endfunction
    endclass

    class child extends uvm_component;
        `uvm_component_utils(child)
        int value;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            uvm_config_db#(int)::set(this, "", "mode", 2);
            if (!uvm_config_db#(int)::get(this, "", "mode", value) || value != 9)
                $fatal(1, "build precedence");
            if (uvm_config_db#(int)::get(this, "", "absent", value))
                $fatal(1, "spurious resource");
        endfunction
        task run_phase(uvm_phase phase);
            uvm_config_db#(int)::wait_modified(this, "", "mode");
            if (!uvm_config_db#(int)::get(this, "", "mode", value) || value != 17 || $time != 2)
                $fatal(1, "config notification");
            $display("G4 config %0d %0d", value, $time);
        endtask
    endclass

    class service_test extends uvm_test;
        `uvm_component_utils(service_test)
        child leaf;
        bit parallel_phase;
        uvm_analysis_port#(int) fanout;
        uvm_analysis_export#(int) relay;
        uvm_tlm_analysis_fifo#(int) a, b;
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        function void build_phase(uvm_phase phase);
            packet p, q, r;
            bit bits[];
            int n;
            string s;
            p = packet::type_id::create("source", this);
            p.tag = 8'h9a;
            p.payload = 16'hcdef;
            if (!$cast(q, p.clone()) || q == p || !q.compare(p)) $fatal(1, "clone");
            q.tag++;
            if (q.compare(p)) $fatal(1, "compare did not detect mutation");
            n = p.pack(bits);
            if (q.unpack(bits) != n || !q.compare(p) || n < 24) $fatal(1, "pack");
            s = p.sprint();
            if (s.len() == 0 || !uvm_is_match("*payload*", s)) $fatal(1, "print");
            $display("G4 object %0d %0d %0d", n, q.tag, q.payload);
            packet::type_id::set_type_override(normal::get_type());
            packet::type_id::set_inst_override(special::get_type(), "lane*", this);
            packet::type_id::set_inst_override(normal::get_type(), "lane0", this);
            q = packet::type_id::create("lane0", this);
            r = packet::type_id::create("other", this);
            $display("G4 factory %s %s", q.get_type_name(), r.get_type_name());
            if (q.get_type_name() != "special" || r.get_type_name() != "normal")
                $fatal(1, "override precedence");
            uvm_config_db#(int)::set(this, "le*", "mode", 9);
            leaf = child::type_id::create("leaf", this);
            fanout = new("fanout", this);
            relay = new("relay", this);
            a = new("a", this);
            b = new("b", this);
        endfunction
        function void connect_phase(uvm_phase phase);
            fanout.connect(relay);
            relay.connect(a.analysis_export);
            relay.connect(b.analysis_export);
        endfunction
        task main_phase(uvm_phase phase);
            phase.raise_objection(this);
            #1;
            parallel_phase = 1;
            phase.drop_objection(this);
        endtask
        task run_phase(uvm_phase phase);
            int x, y, empty;
            uvm_objection obj;
            phase.raise_objection(leaf);
            obj = phase.get_objection();
            obj.set_drain_time(leaf, 3);
            if (obj.get_objection_total(this) != 1) $fatal(1, "objection propagation");
            fanout.write(42);
            if (!a.try_get(x) || !b.try_get(y) || x != 42 || y != 42 || a.try_get(empty))
                $fatal(1, "analysis broadcast");
            $display("G4 tlm %0d %0d", x, y);
            #1;
            uvm_config_db#(int)::set(this, "leaf", "unrelated", 7);
            #1;
            uvm_config_db#(int)::set(this, "leaf", "mode", 17);
            #1;
            if (!parallel_phase || leaf.value != 17) $fatal(1, "parallel phases");
            phase.drop_objection(leaf);
        endtask
        function void check_phase(uvm_phase phase);
            if ($time != 6) $fatal(1, "drain time %0d", $time);
            $display("G4 drain %0d", $time);
        endfunction
    endclass
    initial run_test("service_test");
endmodule
