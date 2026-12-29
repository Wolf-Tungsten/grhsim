package seed_pkg;
    logic [31:0] untouched;
endpackage

interface seed_if;
    logic [63:0] word;
endinterface

module seed_tb;
`ifdef EXTRA_DECLARATION
    logic [129:0] unrelated;
`endif
    seed_if first();
    seed_if second();
    wire [31:0] undriven;
    bit [31:0] two_state;
    logic [63:0] word;
    logic [63:0] copy = word;
    logic [7:0] given = 8'b01xz1001;
    logic [7:0] given_rows [0:1] = '{8'hxx, 8'ha5};
    typedef logic signed [129:0] row_t;
    row_t rows [1:2][4:3];
    for (genvar i = 0; i < 2; i++) begin : cells
        logic [63:0] entry;
    end

    initial begin
        if (given !== 8'b01xz1001 || given_rows[0] !== 8'hxx || given_rows[1] !== 8'ha5 ||
            copy !== word || two_state !== 0 || !$isunknown(undriven) || !$isunknown(seed_pkg::untouched))
            $fatal(1, "non-randomized declarations changed");
        if ($test$plusargs("randomized")) begin
            if ($isunknown({word, first.word, second.word, cells[0].entry, cells[1].entry,
                            rows[1][4], rows[1][3], rows[2][4], rows[2][3]}))
                $fatal(1, "unexpected X/Z in power-up value");
            if (first.word == second.word || first.word == word || cells[0].entry == cells[1].entry ||
                rows[1][4] == rows[1][3] || rows[1][4] == rows[2][4] ||
                rows[2][3][127:64] == rows[2][3][63:0] || rows[2][3][127:64] == 0)
                $fatal(1, "shared instance, row or word stream");
        end else if (!$isunknown(word) || !$isunknown(first.word) || !$isunknown(rows[2][3])) begin
            $fatal(1, "randomized by default");
        end
        $display("INIT %0h %0h %0h %0h", word, first.word, cells[0].entry, rows[2][3]);
        $display("RNG %0h %0h", $urandom, $random);
        $finish;
    end
endmodule
