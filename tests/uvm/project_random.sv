module project_random;
    typedef enum bit [7:0] { A=2, B=50, C=201 } kind_t;
    class item;
        rand kind_t kind;
        rand int n;
        constraint bounds { n inside {[2:4]}; }
    endclass
    class shared_item;
        static rand bit value;
        static constraint fixed_value { value == 1; }
    endclass
    class wide;
        rand bit [63:0] value;
    endclass
    class too_large;
        rand int n;
        constraint residual { n != 0; }
    endclass
    class pair_item;
        rand int x, y;
        constraint ranges { x inside {[$:-2]}; y inside {[2:$]}; }
    endclass
    class cyclic_item;
        randc kind_t k;
        constraint valid { k != B; }
    endclass
    class nested_item;
        rand cyclic_item first, alias_h;
        rand bit is_a;
        constraint same { is_a == (first.k == A); }
        function new();
            first = new;
            alias_h = first;
        endfunction
    endclass
    initial begin
        item a, b;
        shared_item shared_obj;
        kind_t kind;
        int raw;
        wide w;
        too_large big;
        pair_item pair_h;
        nested_item nested;
        kind_t previous;
        bit [63:0] before_value;
        int seen[256];
        shared_obj = new;
        if ($test$plusargs("STATIC_VAR")) void'(shared_obj.randomize());
        if ($test$plusargs("STATIC_MODE")) shared_obj.fixed_value.constraint_mode(0);
        raw = 50;
        if (!$cast(kind, raw) || kind != B) $fatal(1, "legal enum cast");
        raw = 306;
        if ($cast(kind, raw) || kind != B) $fatal(1, "illegal enum cast");
        a = new;
        b = new;
        w = new;
        if ($test$plusargs("LARGE")) begin
            big = new;
            void'(big.randomize());
            $fatal(1, "unexpected success");
        end
        if ($test$plusargs("WIDE")) begin
            assert(w.randomize());
            if (w.value != 64'hffff_ffff_ffff_ffff) $fatal(1, "64-bit replay truncated");
            $display("G4 wide ok");
            $finish;
        end
        assert(a.bounds.constraint_mode());
        a.bounds.constraint_mode(0);
        if (a.bounds.constraint_mode() || !b.bounds.constraint_mode()) $fatal(1, "constraint mode leaked");
        repeat (64) begin
            assert(a.randomize() with { a.n > 5 && a.n < 10; });
            if (a.n < 6 || a.n > 9 || !(a.kind inside {A, B, C})) $fatal(1, "invalid enum/range");
            seen[a.kind]++;
            assert(b.randomize());
            if (b.n < 2 || b.n > 4) $fatal(1, "range");
        end
        if (!seen[A] || !seen[B] || !seen[C]) $fatal(1, "sparse enum");
        a.bounds.constraint_mode(1);
        if (a.randomize() with { n == 7; } || a.n < 6) $fatal(1, "unsat changed field");
        assert(w.randomize());
        before_value = w.value;
        assert(w.randomize());
        if (w.value == before_value || !w.value[63:32]) $fatal(1, "wide random");
        pair_h = new;
        nested = new;
        repeat (8) begin
            assert(pair_h.randomize());
            if (pair_h.x > -2 || pair_h.y < 2) $fatal(1, "signed open ranges");
            assert(nested.randomize());
            previous = nested.first.k;
            if (previous == B || nested.is_a != (previous == A)) $fatal(1, "nested constraint");
            if (nested.randomize() with { first.k == B; } || nested.first.k != previous)
                $fatal(1, "nested rollback");
            assert(nested.randomize());
            if (nested.first.k == previous || nested.first.k == B) $fatal(1, "randc cycle");
        end
        $display("G4 enum ok");
        $finish;
    end
endmodule
