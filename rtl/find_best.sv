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

    logic [15:0] group_used;    // bit g = 1 if group g has any 1 in it
    logic [3:0]  group;         // the winning group, registered
    always_comb
        for (int g = 0; g < 16; g++) group_used[g] = |map[g*16 +: 16];

    always_ff @(posedge clk) group <= pick(group_used);

    assign index = {group, pick(map[group*16 +: 16])};
endmodule
