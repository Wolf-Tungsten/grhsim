module virtual_args;
    class base;
        virtual function int transform(input int value);
            return value;
        endfunction
    endclass

    class derived extends base;
`ifdef BAD_COUNT
        virtual function int transform(input int item, input int extra);
`elsif BAD_TYPE
        virtual function int transform(input shortint item);
`elsif BAD_DIRECTION
        virtual function int transform(inout int item);
`elsif BAD_DEFAULT
        virtual function int transform(input int item = 1);
`else
        virtual function int transform(input int item);
`endif
            return item + 1;
        endfunction
    endclass

`ifdef CHECK_DISPATCH
    initial begin
        derived d;
        base b;
        d = new;
        b = d;
        if (b.transform(.value(41)) != 42 || d.transform(.item(5)) != 6)
            $fatal(1, "virtual dispatch");
        $display("G4 virtual dispatch");
        $finish;
    end
`endif
endmodule
