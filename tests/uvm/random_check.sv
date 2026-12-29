module random_check;
    class base;
        rand bit [2:0] choice;
        constraint valid { choice inside {[1:4]}; }
        int pre_count, post_count;
        function void pre_randomize(); pre_count++; endfunction
        function void post_randomize(); post_count++; endfunction
    endclass
    class weighted extends base;
        constraint distribution_rule { choice dist {0 := 20, 1 := 3, [2:4] :/ 3, 7 := 20}; }
    endclass
    initial begin
        weighted w;
        int count[8];
        int checksum;
        string saved;
        bit [2:0] first;
        w = new;
        repeat (4000) begin
            if (!w.randomize() || w.choice < 1 || w.choice > 4) $fatal(1, "bad solution");
            count[w.choice]++;
            checksum = checksum * 31 + w.choice;
        end
        if (count[1] < 1850 || count[1] > 2150) $fatal(1, "weight");
        for (int i=2; i<=4; i++)
            if (count[i] < 540 || count[i] > 800) $fatal(1, "distribution");
        if (!w.randomize() with { choice == 2; }) $fatal(1, "inline constraint");
        if (w.randomize() with { choice == 5; } || w.choice != 2 ||
            w.pre_count != 4002 || w.post_count != 4001) $fatal(1, "unsatisfiable %0d %0d %0d", w.choice, w.pre_count, w.post_count);
        saved = w.get_randstate();
        if (!w.randomize()) $fatal(1, "first draw");
        first = w.choice;
        w.set_randstate(saved);
        if (!w.randomize() || w.choice != first || w.get_randstate() == saved)
            $fatal(1, "object state");
        w.choice.rand_mode(0);
        if (w.choice.rand_mode() || !w.randomize() || w.choice != first)
            $fatal(1, "disabled field");
        $display("G4 random %0d %0d %0d %0d %0d", count[1], count[2], count[3], count[4], checksum);
        $finish;
    end
endmodule
