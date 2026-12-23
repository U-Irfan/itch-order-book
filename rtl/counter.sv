// Lesson 1: a counter. Counts up by one on each clock tick while enable is 1.
module counter #(
    parameter int WIDTH = 8
) (
    input  logic             clk,
    input  logic             rst,      // synchronous reset, active high
    input  logic             enable,
    output logic [WIDTH-1:0] count
);
    always_ff @(posedge clk) begin
        if (rst)         count <= '0;
        else if (enable) count <= count + 1'b1;
    end
endmodule
