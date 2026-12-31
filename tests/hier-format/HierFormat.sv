module leaf(input logic clk, input logic en, input logic sel, input logic [7:0] x);
  always_ff @(posedge clk) if (en) begin
    $display("LEAF:%m d=%0d", x);
    $display("PLAIN:%0d", x);
    $display("%s", $sformatf("SF:%M:%0d", x));
    $display(sel ? string'("DYN1:%m") : string'("DYN0:%M"));
    $strobe("STROBE:%m");
  end
  generate
    for (genvar j = 0; j < 2; j = j + 1) begin : g_leaf
      always_ff @(posedge clk) if (en) $display("GEN:%m:%0d", j);
    end
  endgenerate
endmodule

module mid(input logic clk, input logic en, input logic sel, input logic [7:0] x);
  leaf u_arr [0:1] (.clk(clk), .en(en), .sel(sel), .x(x));
  generate
    for (genvar i = 0; i < 2; i = i + 1) begin : g_mid
      leaf u_sub (.clk(clk), .en(en), .sel(sel), .x(x));
    end
  endgenerate
endmodule

module HierFormat(input logic clk, input logic en, input logic sel, input logic [7:0] x);
  always_ff @(posedge clk) if (en) $display("TOP:%m");
  mid u_mid (.clk(clk), .en(en), .sel(sel), .x(x));
endmodule
