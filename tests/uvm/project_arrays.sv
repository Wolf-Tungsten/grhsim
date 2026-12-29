module project_arrays;
    class packet;
        rand bit [15:0] data[];
        rand bit [1:0] keep[];
        rand bit last;
        constraint lengths { keep.size() == data.size(); }
    endclass
    initial begin
        packet p;
        int minimum = 2;
        int maximum = 5;
        int old_size;
        bit [15:0] old_data;
        p = new;
        if ($test$plusargs("DEPENDENT")) begin
            void'(p.randomize() with {data.size() == 1; data[0] == last;});
            $fatal(1, "dependent array constraint was ignored");
        end
        repeat (8) begin
            assert(p.randomize() with {
                data.size() inside {[minimum:maximum]};
                foreach(data[i]) {
                    data[i] dist { '1 :/ 5, [0:65534] :/ 0 };
                    keep[i] == '1;
                }
                last == 1;
            });
            if (p.data.size() < 2 || p.data.size() > 5 || p.keep.size() != p.data.size() || !p.last)
                $fatal(1, "invalid linked array sizes");
            foreach(p.data[i]) begin
                if (p.data[i] != '1 || p.keep[i] != 3) $fatal(1, "wrong element distribution");
            end
            old_size = p.data.size();
            old_data = p.data[0];
            if (p.randomize() with { data.size() == 1; data[0] == 1; last == 2; })
                $fatal(1, "impossible bit constraint");
            if (p.data.size() != old_size || p.data[0] != old_data) $fatal(1, "array rollback");
        end
        $display("G4 arrays ok");
        $finish;
    end
endmodule
