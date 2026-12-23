// Finds the highest (or lowest) bit that is 1 in a 256-bit map.
//
// Two steps, with a register between them: pick the right group of 16, then
// the right bit inside it. index is correct 1 clock after map stops changing.
module find_best #(
    parameter logic HIGHEST = 1'b1
) (
    input  logic         clk,
    input  logic [255:0] map,
    output logic [7:0]   index      // meaningless if map is all zeros
);
    function automatic logic [3:0] pick(input logic [15:0] bits);
        pick = '0;
        if (HIGHEST) begin
            for (int i = 0; i < 16; i++)  if (bits[i]) pick = i[3:0];
        end else begin
            for (int i = 15; i >= 0; i--) if (bits[i]) pick = i[3:0];
        end
    endfunction

    // TODO
    //  1. group_used: 16 bits, bit g = 1 if group g of map has any 1 in it
    //  2. group: pick(group_used), stored in a register
    //  3. index: {group, pick(the 16 map bits of that group)}
    assign index = '0;   // placeholder: delete this line
endmodule
