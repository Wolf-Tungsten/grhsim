module Tree(input logic clk, input logic signed [1:0] a, b, c, input logic [1:0] sel,
            input logic [40:0] code, input logic [31:0] instr,
            input logic [2:0] sew, lmul, nf, input logic [63:0] word64,
            output logic [7:0] branches, output logic [1:0] result,
            output logic [4:0] signed_path, signed_result, output logic [5:0] flags,
            output logic [15:0] terms, replicas, output logic [11:0] decode,
            output logic [11:0] field_decode, output logic [7:0] wide_decode,
            output logic wrote_root, wrote_mix, wrote_path);
    logic signed [1:0] root, mix, left, right, shared_path, routed;
    logic [40:0] positive, negative;
    logic [7:0] x_terms, z_terms;
    logic [3:0] x_pair, z_pair;
    logic [40:0] fields, fields_n;
    logic [7:0] mixed, repeated, opposed, sparse;
    logic [63:0] reversed;

    // Consumers precede producers. The same values drive both data and enables.
    initial begin
        wrote_root = 0;
        wrote_mix = 0;
        wrote_path = 0;
    end
    always @(posedge clk) begin
        if (|root) wrote_root <= ~wrote_root;
        if (&mix) wrote_mix <= ~wrote_mix;
        if (shared_path) wrote_path <= ~wrote_path;
    end

    assign flags = {&root, |root, ~&left, ~|right, !shared_path, &mix};
    assign signed_path = shared_path;
    assign signed_result = root;
    assign result = root;
    assign branches = {shared_path, left, right, mix};
    assign root = (~left & right) | (mix & shared_path);
    assign mix = sel[0] ? left : right;
    assign left = (shared_path & b) | (~a & c);
    assign right = (shared_path | ~b) & (a | c);
    // Routing can preserve Z. Logic on either branch consumes Z as X.
    assign shared_path = routed;
    assign routed = sel ? a : b;

    // A VectorDecodeChannel product term. Double inversion consumes Z as X,
    // while the direct positive literals in z_terms retain it.
    assign negative = ~code;
    assign positive = ~negative;
    assign x_terms = {positive[3], positive[22], negative[5], negative[6],
                      negative[7], negative[12], negative[13], negative[32]};
    assign z_terms = {code[3], code[22], negative[5], negative[6],
                      negative[7], negative[12], negative[13], negative[32]};
    // Opposite literals of an unknown bit must still reduce to X.
    assign x_pair = {positive[40], negative[40], positive[40], negative[40]};
    assign z_pair = {code[0], negative[0], code[0], negative[0]};
    assign terms = {x_terms, z_terms};
    assign replicas = {{2{x_terms[7:6]}}, {2{z_terms[7:6]}}, x_pair, z_pair};
    assign decode = {&x_terms, |x_terms, ~&x_terms, ~|x_terms,
                     &z_terms, |z_terms, ~&z_terms, ~|z_terms,
                     &x_pair, |x_pair, &z_pair, |z_pair};

    // Use both ends of every field, directly and through the shared decoder word.
    assign fields = {nf, lmul, sew, instr};
    assign fields_n = ~fields;
    assign mixed = {fields[40], fields_n[38], fields[37], fields_n[35],
                    fields[34], fields_n[32], fields[31], fields_n[0]};
    assign repeated = {nf[2], nf[2], ~lmul[0], ~lmul[0], sew[2], sew[2], ~instr[0], ~instr[0]};
    assign opposed = {fields[40], fields_n[40], fields_n[35], fields_n[35],
                      fields[34], fields[34], fields_n[0], fields_n[0]};
    assign field_decode = {&mixed, |mixed, ~&mixed, ~|mixed,
                           &repeated, |repeated, ~&repeated, ~|repeated,
                           &opposed, |opposed, ~&opposed, ~|opposed};

    assign sparse = {word64[63], ~word64[62], word64[37], ~word64[36],
                     word64[3], ~word64[2], word64[1], ~word64[0]};
    // Reverse the lanes so a full-width selection still uses single-bit slices.
    assign reversed = {
        word64[0],  word64[1],  word64[2],  word64[3],  word64[4],  word64[5],  word64[6],  word64[7],
        word64[8],  word64[9],  word64[10], word64[11], word64[12], word64[13], word64[14], word64[15],
        word64[16], word64[17], word64[18], word64[19], word64[20], word64[21], word64[22], word64[23],
        word64[24], word64[25], word64[26], word64[27], word64[28], word64[29], word64[30], word64[31],
        word64[32], word64[33], word64[34], word64[35], word64[36], word64[37], word64[38], word64[39],
        word64[40], word64[41], word64[42], word64[43], word64[44], word64[45], word64[46], word64[47],
        word64[48], word64[49], word64[50], word64[51], word64[52], word64[53], word64[54], word64[55],
        word64[56], word64[57], word64[58], word64[59], word64[60], word64[61], word64[62], word64[63]};
    assign wide_decode = {&sparse, |sparse, ~&sparse, ~|sparse,
                          &reversed, |reversed, ~&reversed, ~|reversed};
endmodule
