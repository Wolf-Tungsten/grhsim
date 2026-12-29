module Alignment(
    input  logic clk, rst, en,
    input  logic [1:0] addr,
    input  logic [3:0] data,
    input  logic gate_sel,
    output logic [63:0] result,
    output logic [7:0] choices,
    output logic [63:0] gates,
    output logic [7:0] gate_bits,
    output logic [7:0] signed_reads,
    output logic [31:0] algebra,
    output logic [63:0] boundary, shifts,
    output logic [24:0] matches_out
);
    import "DPI-C" function void record_data(input int payload);

    logic [5:0] rises, falls;
    logic [3:0] mem [0:2];
    logic [3:0] signed_mem [0:3];
    wire signed [1:0] signed_addr = addr;
    always @(posedge clk) begin
        if (rst) begin
            signed_mem[0] <= 4'h5;
            signed_mem[1] <= 4'h6;
            signed_mem[2] <= 4'h7;
            signed_mem[3] <= 4'h8;
        end else if (en) signed_mem[signed_addr] <= data;
    end
    // A negative signed address and a valid unsigned address can share the
    // same bits. Read both to expose an out-of-bounds write to a real row.
    assign signed_reads = {signed_mem[signed_addr], signed_mem[addr]};
    logic [3:0] q, branch;

    always @(posedge clk) begin
        if (rst) begin
            rises <= 0;
            q <= 0;
        end else begin
            rises <= rises + 1'b1;
            if (en) begin
                mem[addr] <= data;
                q <= data;
            end
            record_data(data);
        end
    end
    always @(negedge clk) begin
        if (rst) falls <= 0;
        else falls <= falls + 1'b1;
    end
    always_comb begin
        if (en) branch = data;
        else branch = 4'b0101;
    end

    wire [3:0] read_data = mem[addr];
    wire [3:0] conditional = en ? data : 4'b0101;
    wire [3:0] gated = en ? read_data : 4'bxxxx;
    wire [3:0] sum = data + 4'd2;
    wire [3:0] shifted = data << addr;
    wire [3:0] quotient = data / addr;
    wire [7:0] extended = $signed(data);
    // Merge Z/Z to X when the selector is ambiguous, including
    // when both arms share the same value and mask.
    assign choices = {en ? data : 4'bz01z, en ? data : data};
    // The stimulus enumerates the Cartesian product of two four-state pairs.
    wire [1:0] x = data[3:2];
    wire [1:0] y = data[1:0];
    wire [1:0] nx = ~x;
    logic [1:0] zmatch, xmatch, dz, dx, extended_z, extended_x;
    logic [1:0] member;
    always_comb begin
        case (x) inside
            2'b1?: member = 1;
            [2'd0:2'd1]: member = 2;
            y: member = 3;
            default: member = 0;
        endcase
        casez (x)
            2'b10: zmatch = 1;
            2'bx?: zmatch = 2;
            2'b?1: zmatch = 3;
            default: zmatch = 0;
        endcase
        casex (x)
            2'b01: xmatch = 1;
            2'b1?: xmatch = 2;
            default: xmatch = 0;
        endcase
        casez (x)
            y: dz = 1;
            ~y: dz = 2;
            default: dz = 0;
        endcase
        casex (x)
            y: dx = 1;
            ~y: dx = 2;
            default: dx = 0;
        endcase
        casez ($signed(x))
            4'sb11?0: extended_z = 1;
            4'sbxxx?: extended_z = 2;
            default: extended_z = 0;
        endcase
        casex (x)
            4'b1??0: extended_x = 1;
            4'b0?1?: extended_x = 2;
            default: extended_x = 0;
        endcase
    end
    assign matches_out = {$unsigned($signed(data)) ==? 2'b1?, data ==? 2'b1?, $signed(data) ==? 2'sb1?,
                          data inside {2'b1?}, data !=? 4'bx10z,
                          member, x inside {y, 2'b1?}, x inside {[2'd1:2'd2]},
                          extended_z, extended_x, dz, dx, zmatch, xmatch,
                          x ==? y, x !=? y, y ==? x, y !=? x};
    wire sel = ~gate_sel;
    assign algebra = {x == y, x != y, x === y, x !== y,
                      x < y, x <= y, $signed(x) < $signed(y), $signed(x) <= $signed(y),
                      x + y, x - y, x * y, x ^ y, x ~^ y, x & y, x | y, nx,
                      &x, |x, ^x, ~^x, sel ? nx : nx, sel ? nx : ~y};
    // Exercise bit 63 of the internal encoding. The two ends can disagree
    // independently, so a known mismatch can coexist with an unknown sign.
    wire [31:0] left = {x[1], 30'b0, x[0]};
    wire [31:0] right = {y[1], 30'b0, y[0]};
    wire [31:0] addend = left + right;
    wire [31:0] delta = left - right;
    wire [31:0] merged = sel ? ~left : ~right;
    wire [31:0] dense = {16{x}};
    assign boundary = {left == right, left != right, left < right, left <= right,
                       $signed(left) < $signed(right), $signed(left) <= $signed(right),
                       left == 32'h80000000, right != 32'h00000001,
                       &dense, ~&dense, |dense, ~|dense, ^dense, ~^dense, !dense, !left,
                       addend[31:24], addend[7:0], delta[31:24], delta[7:0],
                       merged[31:24], merged[7:0]};
    wire [63:0] spread = {x, 60'h123456789abcdef, x};
    wire [6:0] amount = {y[1], 5'b11111, y[0]};
    wire [63:0] ar = $signed(spread) >>> amount;
    wire [63:0] lr = spread >> amount;
    wire [63:0] ll = spread << amount;
    assign shifts = {ar[63:56], ar[7:0], lr[63:56], lr[7:0], ll[63:56], ll[7:0],
                     x << y, x >> y, $signed(x) >>> y, x / y, x % y,
                     $signed(x) / $signed(y), $signed(x) % $signed(y), x >>> y};
    assign result = {data, rises, falls, read_data, gated, q, branch, conditional,
                     sum, shifted, quotient, data == 4'b1010, data === 4'b10xz,
                     data[addr], &data, extended, data & 4'b1010};

    // Case equality produces a known result even when its inputs contain X/Z.
    wire [3:0] enabled = {4{gate_sel === 1'b1}};
    wire [3:0] mask = {data[2] === 1'b1, data[1] === 1'b0,
                       data[0] === 1'bz, data[3] === 1'bx};
    wire [3:0] inverted = ~data;
    assign gates = {gate_sel ? data : 4'b0, gate_sel ? 4'b0 : data,
                    gate_sel ? inverted : 4'b0, gate_sel ? 4'b0 : inverted,
                    gate_sel ? mask : 4'b0, gate_sel ? 4'b0 : mask,
                    addr ? data : 4'b0, addr ? 4'b0 : data,
                    data & 4'b0101, 4'b1010 | data,
                    mask & data, data | mask,
                    data & enabled, enabled | data,
                    data & inverted, data | inverted};
    assign gate_bits = {gate_sel ? data[0] : 1'b0, gate_sel ? 1'b0 : data[0],
                        gate_sel ? inverted[0] : 1'b0, gate_sel ? 1'b0 : inverted[0],
                        gate_sel ? mask[0] : 1'b0, gate_sel ? 1'b0 : mask[0],
                        data[0] & data[0], data[0] | data[0]};
endmodule
