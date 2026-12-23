// Bytes in, best bid and ask out.
module itch_top
    import itch_pkg::*;
(
    input  logic        clk,
    input  logic        rst,
    output logic        ready,
    input  logic        in_valid,
    input  logic [7:0]  in_data,

    output logic        bbo_valid,
    output logic        bid_present,
    output logic [31:0] bid_price,
    output logic [31:0] bid_shares,
    output logic        ask_present,
    output logic [31:0] ask_price,
    output logic [31:0] ask_shares,

    output logic        err_length,
    output logic        err_miss,
    output logic        err_collision,
    output logic        err_overrun
);
    logic        op_valid, is_buy;
    op_t         op;
    logic [15:0] locate;
    logic [63:0] ref_num, new_ref;
    logic [31:0] shares, price;

    itch_parser parser (.*);
    order_book  book   (.*);
endmodule
