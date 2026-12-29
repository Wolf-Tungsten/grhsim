module cov_check;
    bit [1:0] addr;
    bit wr, valid;
    covergroup operations;
        region: coverpoint addr iff (valid) {
            bins low = {[0:1]};
            bins high = {2};
            illegal_bins reserved = {3};
        }
        direction: coverpoint wr { bins rd = {0}; bins write_op = {1}; }
        pairs: cross region, direction;
    endgroup
    operations cg;
    initial begin
        int hits, total;
        real pct;
        cg = new;
        valid = 1;
        repeat (2) cg.sample();
        wr = 1;
        cg.sample();
        addr = 2;
        cg.sample();
        pct = cg.get_inst_coverage(hits, total);
        $display("G4 partial %0d %0d", hits, total);
        if (hits != 7 || total != 8 || pct < 91.6 || pct > 91.7) $fatal(1, "partial coverage");
        wr = 0;
        valid = 0;
        cg.sample();
        pct = cg.get_inst_coverage(hits, total);
        if (hits != 7) $fatal(1, "iff");
        valid = 1;
        cg.sample();
        pct = cg.get_inst_coverage(hits, total);
        if (hits != 8 || pct != 100.0) $fatal(1, "cross incomplete");
        if ($test$plusargs("ILLEGAL")) begin
            addr = 3;
            cg.sample();
        end
        $display("G4 complete %0d %0d", hits, total);
        $finish;
    end
endmodule
