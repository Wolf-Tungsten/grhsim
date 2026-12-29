package handles;
    int constructed;
    class base;
        static int instances = 10;
        int value;
        base peer;
        function new(int tag);
            constructed++;
            instances++;
            value = tag;
        endfunction
        virtual function int read();
            return value;
        endfunction
    endclass
    class derived extends base;
        function new(int tag);
            super.new(tag);
        endfunction
        function int read();
            return 2 * super.read();
        endfunction
    endclass
    derived singleton = new(7);
endpackage

interface handle_bus #(parameter int W = 8);
    bit [W-1:0] data;
    modport source(output data);
    modport sink(input data);
endinterface

module objects;
    import handles::*;
    handle_bus one(), two();
    class slot #(type T = int);
        static T stored;
    endclass

    initial begin
        base alias_handle, other;
        derived result;
        virtual handle_bus actual;
        if (constructed != 1 || base::instances != 11 || singleton.read() != 14)
            $fatal(1, "static initialization");
        alias_handle = singleton;
        other = new(2);
        result = singleton;
        if ($cast(result, other) || result != singleton)
            $fatal(1, "invalid downcast");
        alias_handle.peer = other;
        other.peer = alias_handle;
        singleton = null;
        other = null;
        fork
            begin
                #1;
                alias_handle.value = 9;
                alias_handle.peer.value++;
            end
            begin
                #2;
                if (!$cast(result, alias_handle.peer.peer) || result.read() != 18 ||
                    alias_handle.peer.read() != 3 || constructed != 2)
                    $fatal(1, "alias or lifetime");
            end
        join
        alias_handle.peer.peer = null;
        alias_handle.peer = null;
        alias_handle = null;
        if ($test$plusargs("NULL_OBJECT")) $display("%0d", alias_handle.read());
        slot#(virtual handle_bus)::stored = one;
        actual = slot#(virtual handle_bus)::stored;
        actual.data = 11;
        actual = two;
        actual.data = 22;
        slot#(virtual handle_bus.source)::stored = one.source;
        if (slot#(virtual handle_bus.sink)::stored != null ||
            slot#(virtual handle_bus#(4))::stored != null)
            $fatal(1, "distinct specializations merged");
        if (one.data != 11 || two.data != 22)
            $fatal(1, "virtual interfaces aliased");
        actual = null;
        if ($test$plusargs("NULL_VIF")) actual.data = 1;
        $display("G4 objects %0d %0d %0d %0d", constructed, base::instances, one.data, two.data);
        $finish;
    end
endmodule
