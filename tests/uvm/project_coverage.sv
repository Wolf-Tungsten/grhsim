module project_coverage;
    typedef enum bit[7:0] { FIRST=0, SECOND=9, LAST=250 } tag_t;
    tag_t tag;
    int data;
    covergroup histogram(input int last);
        option.per_instance = 1;
        tag_point: coverpoint tag;
        ranges: coverpoint data { bins group_bins[3] = {[0:last]}; }
        pair: cross tag_point, ranges;
    endgroup
    histogram a, b;
    typedef struct { bit valid; bit [32:0] value; } observation_t;
    covergroup addition with function sample(input observation_t obs, input bit active);
        result: coverpoint obs.value iff (active) {
            bins below = {[0:33'hffffffff]} iff (obs.valid);
            bins boundary = {33'h100000000};
            bins above = {[33'h100000001:$]};
        }
    endgroup
    addition sums;
    bit [7:0] operand;
    covergroup weighted;
        high: coverpoint operand { option.auto_bin_max = 4; option.weight = 0; }
        low: coverpoint operand { bins separate[] = {[0:1]}; }
    endgroup
    weighted points;
    initial begin
        int hits, total;
        real pct;
        observation_t item;
        points = new;
        points.sample();
        if (points.high.get_coverage() != 25.0 || points.get_inst_coverage() != 50.0)
            $fatal(1, "automatic bins or point weights");
        sums = new;
        item = '{0, 5};
        sums.sample(item, 1);
        item.valid = 1;
        sums.sample(item, 1);
        item.value = 33'h100000000;
        sums.sample(item, 0);
        sums.sample(item, 1);
        item.value++;
        sums.sample(item, 1);
        a = new(8);
        b = new(5);
        tag = FIRST;
        data = 0;
        a.sample();
        b.sample();
        tag = SECOND;
        data = 2;
        a.sample();
        b.sample();
        tag = LAST;
        data = 8;
        a.sample();
        pct = a.get_inst_coverage(hits, total);
        if (total != 15 || hits != 8 || pct < 66.66 || pct > 66.67) $fatal(1, "A bins");
        pct = b.get_inst_coverage(hits, total);
        if (total != 15 || hits != 6 || pct < 51.85 || pct > 51.86) $fatal(1, "B bins");
        pct = a.get_coverage();
        if (pct < 59.25 || pct > 59.26) $fatal(1, "type average");
        $display("G4 grouped %0.2f%%", pct);
        $finish;
    end
endmodule
