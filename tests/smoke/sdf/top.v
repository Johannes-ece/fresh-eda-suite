// fresh-eda-suite smoke test: a two-gate netlist, y = !a & b.
`timescale 1ns / 1ps

module top (
    input  a,
    input  b,
    output y
);
  wire n1;
  INV u1 (
      .A(a),
      .Y(n1)
  );
  AND2 u2 (
      .A(n1),
      .B(b),
      .Y(y)
  );
endmodule
