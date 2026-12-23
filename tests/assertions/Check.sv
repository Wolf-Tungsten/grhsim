module Check(input logic clk, valid, ready, expected, input logic [3:0] data, output logic q);
  always_ff @(posedge clk) q <= valid;
  check_valid: assert property (@(posedge clk) valid)
    else $fatal(0, "valid must be high");
  old_q: assert property (@(posedge clk) q == expected);
  at_fall: assert property (@(negedge clk) valid |-> ready)
    else $warning("not ready");
  combination: assert property (@(negedge clk) not (valid and !ready))
    else $info("combination failed");
  check_data: assert property (@(posedge clk) data[0] || data[1]) else ;
  conditional: assert property (@(negedge clk) if (valid) ready else !ready)
    else $warning("conditional failed");
  width_check: assert property (@(posedge clk) $bits(data) == 4 && $unsigned(data) == 0);
  same_clock: assert property (@(posedge clk) !clk);
  sequence accepted; valid ##0 ready; endsequence
  property handshake(a, b); @(negedge clk) a |-> b; endproperty
  named: assert property (handshake(valid, ready)) else $warning("named failed");
  assert property (@(negedge clk) accepted) $info("accepted"); else ;

  localparam logic X = 1'bx;
  xcheck: assert property (@(posedge clk) (^data !== 1'bx)) else $fatal(1, "skipped");
  xparam: assert property (@(posedge clk) valid !== X);
  unknown: assert property (@(posedge clk) !$isunknown(data));
  property next_cycle; @(posedge clk) valid |=> ready; endproperty
  future: assert property (next_cycle) else $fatal(1, "skipped");
  history: assert property (@(posedge clk) $past(valid));
  disabled: assert property (@(posedge clk) disable iff (ready) valid);
  dynamic: assert property (@(posedge clk) valid) $display("skipped"); else $error("%d", q);
endmodule
