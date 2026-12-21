// fresh-eda-suite smoke test: annotates top.sdf and measures one transition through both cells.
// a falls at 10 ns with b = 1: u1 (2 ns) + interconnect (0.5 ns) + u2 (3 ns) puts y's rise at
// 15.5 ns. Without the SDF the cells' own delays give 12 ns.
`timescale 1ns / 1ps

module tb;
  reg  a = 1'b1;
  reg  b = 1'b1;
  wire y;
  real t_rise;

  top dut (
      .a(a),
      .b(b),
      .y(y)
  );

  initial begin
    $sdf_annotate("top.sdf", dut);
    #10 a = 1'b0;
    @(posedge y) t_rise = $realtime;
    if (t_rise > 15.49 && t_rise < 15.51) $display("SDF_OK y rose at %0.3f ns", t_rise);
    else $display("SDF_FAIL y rose at %0.3f ns, expected 15.500", t_rise);
    $finish;
  end
endmodule
