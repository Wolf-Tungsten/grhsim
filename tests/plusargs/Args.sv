module Reader #(parameter FORMAT = "limit=%d", parameter [31:0] DEFAULT = 19)
    (output wire [31:0] value);
    reg [31:0] parsed;
    initial if (!$value$plusargs(FORMAT, parsed)) parsed = DEFAULT;
    assign value = parsed;
endmodule

module Args(
    input logic clock,
    output wire [31:0] limit,
    output wire enabled,
    output logic sampled,
    output logic guarded,
    output logic [7:0] sequential, combined, choice,
    output logic [7:0] saved, prior,
    output wire [7:0] declared,
    output logic [7:0] mode,
    output logic [11:0] mask,
    output logic found,
    output logic [7:0] step, binary, octal,
    output logic [23:0] word,
    output logic [7:0] high,
    output real rate,
    output string path
);
    Reader reader(limit);
    assign enabled = $test$plusargs("verbose");
    always_ff @(posedge clock) sampled <= $test$plusargs("verbose");
    always @(posedge clock) begin
        if ($test$plusargs("verbose")) guarded <= 1;
        void'($value$plusargs("step=%d", sequential));
    end
    always_comb begin
        combined = 99;
        void'($value$plusargs("octal=%o", combined));
    end
    logic [7:0] tmp = 6;
    integer success = $value$plusargs("limit=%d", tmp);
    assign declared = tmp;
    logic [71:0] wide;
    logic successFlag;
    localparam DEFAULT_BYTE = 8'd27;
    initial begin
        successFlag = $value$plusargs("limit=%d", saved);
        if (!successFlag) saved = 22;
        prior = DEFAULT_BYTE;
        void'($value$plusargs("octal=%o", prior));
        choice = !$test$plusargs("verbose") ? 13 : 14;
        if ($test$plusargs("verbose")) mode = 5;
        else mode = 3;
        mask = 12'h123;
        found = $value$plusargs("mask=%h", mask);
        if (!$value$plusargs("step=%d", step)) step = 2;
        void'($value$plusargs("binary=%b", binary));
        void'($value$plusargs("octal=%o", octal));
        void'($value$plusargs("word=%s", word));
        void'($value$plusargs("wide=%x", wide));
        if (!$value$plusargs("rate=%f", rate)) rate = 0.5;
        path = "missing";
        void'($value$plusargs("path=%s", path));
    end
    assign high = wide[71:64];
endmodule
