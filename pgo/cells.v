// fresh-eda-suite PGO workload: a small public cell library in the style of a gate-level standard
// cell library. It exercises what SDF gate-level simulation spends its time on: module paths
// (plain, conditional and edge-sensitive), user-defined primitives, timing checks with a
// notifier, and $realtime margin monitors in every flip-flop.
`timescale 1ns / 1ps

primitive fes_udp_mux2 (Y, A0, A1, S);
  output Y;
  input A0, A1, S;
  table
  // A0 A1 S : Y
     0  ?  0 : 0;
     1  ?  0 : 1;
     ?  0  1 : 0;
     ?  1  1 : 1;
     0  0  ? : 0;
     1  1  ? : 1;
  endtable
endprimitive

primitive fes_udp_dff (Q, D, CK, NOTIFIER);
  output Q;
  reg Q;
  input D, CK, NOTIFIER;
  initial Q = 1'b0;
  table
  // D CK  NOTIFIER : Q : Q+
     0 (01) ?       : ? : 0;
     1 (01) ?       : ? : 1;
     ? (?0) ?       : ? : -;
     * ?    ?       : ? : -;
     ? ?    *       : ? : x;
  endtable
endprimitive

`celldefine
module fes_inv (
    input  A,
    output Y
);
  not (Y, A);
  specify
    (A => Y) = (0.03, 0.02);
  endspecify
endmodule
`endcelldefine

`celldefine
module fes_nand2 (
    input  A,
    input  B,
    output Y
);
  nand (Y, A, B);
  specify
    (A => Y) = (0.04, 0.03);
    (B => Y) = (0.04, 0.03);
  endspecify
endmodule
`endcelldefine

`celldefine
module fes_nor2 (
    input  A,
    input  B,
    output Y
);
  nor (Y, A, B);
  specify
    (A => Y) = (0.05, 0.03);
    (B => Y) = (0.05, 0.03);
  endspecify
endmodule
`endcelldefine

`celldefine
module fes_xor2 (
    input  A,
    input  B,
    output Y
);
  xor (Y, A, B);
  specify
    if (B == 1'b0) (A => Y) = (0.06, 0.05);
    if (B == 1'b1) (A => Y) = (0.07, 0.06);
    if (A == 1'b0) (B => Y) = (0.06, 0.05);
    if (A == 1'b1) (B => Y) = (0.07, 0.06);
  endspecify
endmodule
`endcelldefine

`celldefine
module fes_mux2 (
    input  A0,
    input  A1,
    input  S,
    output Y
);
  fes_udp_mux2 u0 (Y, A0, A1, S);
  specify
    if (S == 1'b0 && A1 == 1'b0) (A0 => Y) = (0.05, 0.04);
    if (S == 1'b0 && A1 == 1'b1) (A0 => Y) = (0.05, 0.04);
    if (S == 1'b1 && A0 == 1'b0) (A1 => Y) = (0.05, 0.04);
    if (S == 1'b1 && A0 == 1'b1) (A1 => Y) = (0.05, 0.04);
    (S => Y) = (0.06, 0.05);
  endspecify
endmodule
`endcelldefine

`celldefine
module fes_dff (
    input  CK,
    input  D,
    output Q
);
  reg  notifier;
  real t_clock;
  real t_data;
  real margin_min;

  fes_udp_dff u0 (Q, D, CK, notifier);

  initial begin
    t_clock    = 0.0;
    t_data     = 0.0;
    margin_min = 1.0e9;
  end

  // Margin monitors as gate-level libraries have them: one $realtime per clock and data edge.
  always @(posedge CK) begin
    t_clock = $realtime;
    if (t_clock - t_data < margin_min) margin_min = t_clock - t_data;
  end
  always @(D) t_data = $realtime;

  specify
    (posedge CK => (Q +: D)) = (0.10, 0.09);
    $setuphold(posedge CK, D, 0.05, 0.02, notifier);
  endspecify
endmodule
`endcelldefine
