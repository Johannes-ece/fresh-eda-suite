// fresh-eda-suite smoke test: two toy cells with unit module path delays. The SDF file replaces
// these delays; the test bench checks that it did.
`timescale 1ns / 1ps

module INV (
    input  A,
    output Y
);
  not (Y, A);
  specify
    (A => Y) = (1.0, 1.0);
  endspecify
endmodule

module AND2 (
    input  A,
    input  B,
    output Y
);
  and (Y, A, B);
  specify
    (A => Y) = (1.0, 1.0);
    (B => Y) = (1.0, 1.0);
  endspecify
endmodule
