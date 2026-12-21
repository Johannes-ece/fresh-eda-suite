// fresh-eda-suite smoke test: the property SymbiYosys proves on the counter. After a reset in the
// first cycle the count never leaves 0..9; the property is 1-inductive.
module counter_check (
    input logic clk,
    input logic rst
);

  logic [3:0] count;
  logic       first = 1'b1;

  counter dut (
      .clk  (clk),
      .rst  (rst),
      .count(count)
  );

  always_ff @(posedge clk) first <= 1'b0;

  always_comb begin
    if (first) assume (rst);
    else assert (count <= 4'd9);
  end

endmodule
