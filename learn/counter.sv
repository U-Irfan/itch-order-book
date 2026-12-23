// Lesson 1: a counter. Counts up by one on each clock tick while enable is 1.
module counter #(
    parameter int WIDTH = 8
) (
    input  logic             clk,
    input  logic             rst,      // synchronous reset, active high
    input  logic             enable,
    output logic [WIDTH-1:0] count
);
    // TODO: on each rising clock edge
    //   if rst is 1, set count to 0
    //   otherwise, if enable is 1, add one
    assign count = '0;   // placeholder: delete this line
endmodule
