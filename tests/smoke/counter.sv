// fresh-eda-suite smoke test: a decimal counter, 0 to 9 and around.
module counter (
    input  logic       clk,
    input  logic       rst,
    output logic [3:0] count
);

  localparam logic [3:0] LAST = 4'd9;

  always_ff @(posedge clk) begin
    if (rst || count == LAST) count <= 4'd0;
    else count <= count + 4'd1;
  end

endmodule
