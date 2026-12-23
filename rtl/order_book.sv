// Keeps the book for ONE stock and publishes the best bid and best ask.
//
// Three kinds of storage:
//   order RAM  : order id -> side, price level, shares left
//   level RAMs : price level -> total shares (one RAM for bids, one for asks)
//   bitmaps    : one bit per level, 1 = there are shares here
module order_book
    import itch_pkg::*;
#(
    parameter logic [15:0] LOCATE     = 16'd1,          // stock to track
    parameter logic [31:0] BASE_PRICE = 32'd1_000_000,  // level 0 = $100.00
    parameter int          ORDER_AW   = 12              // 2^12 = 4096 order slots
) (
    input  logic        clk,
    input  logic        rst,
    output logic        ready,          // 0 while memories are being cleared

    input  logic        op_valid,
    input  op_t         op,
    input  logic [15:0] locate,
    input  logic [63:0] ref_num,
    input  logic [63:0] new_ref,
    input  logic        is_buy,
    input  logic [31:0] shares,
    input  logic [31:0] price,

    output logic        bbo_valid,      // 1-clock pulse: outputs below updated
    output logic        bid_present,
    output logic [31:0] bid_price,
    output logic [31:0] bid_shares,
    output logic        ask_present,
    output logic [31:0] ask_price,
    output logic [31:0] ask_shares,

    output logic        err_miss,       // order id not in the table
    output logic        err_collision,  // slot already taken, order dropped
    output logic        err_overrun     // op arrived while busy
);
    localparam int LEVEL_AW = 8;                    // 256 price levels
    localparam int LEVELS   = 1 << LEVEL_AW;
    localparam logic [31:0] TICK = 32'd100;         // 1 cent in ITCH units
    localparam int TAG_W    = 64 - ORDER_AW;
    localparam int ENTRY_W  = 1 + TAG_W + 1 + 1 + LEVEL_AW + 32;

    typedef enum logic [3:0] {
        S_INIT, S_IDLE,
        S_LOOKUP, S_CAPTURE, S_CHECK,                       // find the order
        S_LVL_READ, S_LVL_CAPTURE, S_LVL_MATH, S_LVL_WRITE, // fix its level
        S_GROUP, S_BEST, S_QTY_READ, S_PUBLISH              // report
    } state_t;
    state_t state;

    // The operation being worked on, copied from the inputs.
    op_t                 cur_op;
    logic [63:0]         cur_ref, cur_new_ref;
    logic                cur_buy;
    logic [31:0]         cur_shares, cur_price;
    logic                add_pending;   // second half of a replace still to do

    // ---- price -> level ----------------------------------------------------
    // level = offset / 100. Dividers are big and slow, so multiply by
    // 5243 / 2^19 instead. That is exact for every offset below 43690.
    logic [31:0]         offset;
    logic [27:0]         product;
    logic                in_window;
    logic [LEVEL_AW-1:0] cur_level;
    logic                cur_in_window;
    assign offset    = cur_price - BASE_PRICE;
    assign in_window = (cur_price >= BASE_PRICE) && (offset < LEVELS * TICK);
    assign product   = offset[14:0] * 13'd5243;

    // ---- order RAM ---------------------------------------------------------
    logic                ord_we;
    logic [ORDER_AW-1:0] ord_waddr, clear_addr;
    logic [ENTRY_W-1:0]  ord_wdata, ord_rdata;
    ram #(.AW(ORDER_AW), .DW(ENTRY_W)) order_ram (
        .clk, .we(ord_we), .waddr(ord_waddr), .wdata(ord_wdata),
        .raddr(cur_ref[ORDER_AW-1:0]), .rdata(ord_rdata));

    // The entry, captured in registers so S_CHECK starts from a clean clock edge.
    logic                e_valid, e_buy, e_in_window;
    logic [TAG_W-1:0]    e_tag;
    logic [LEVEL_AW-1:0] e_level;
    logic [31:0]         e_shares;
    always_ff @(posedge clk)
        if (state == S_CAPTURE)
            {e_valid, e_tag, e_buy, e_in_window, e_level, e_shares} <= ord_rdata;

    // Many ids share one slot, so compare the rest of the id (the tag) too.
    logic hit;
    assign hit = e_valid && (e_tag == cur_ref[63:ORDER_AW]);

    logic [31:0] take;      // shares leaving the order
    assign take = (cur_op == OP_REDUCE && cur_shares < e_shares) ? cur_shares
                                                                 : e_shares;

    // ---- level RAMs --------------------------------------------------------
    logic                lvl_buy, lvl_add;
    logic [LEVEL_AW-1:0] lvl_addr;
    logic [31:0]         lvl_amount;
    logic [31:0]         bid_q, ask_q, lvl_old, lvl_new;
    logic [LEVEL_AW-1:0] best_bid, best_ask;
    logic                clearing, lvl_we;
    logic [LEVEL_AW-1:0] lvl_waddr, bid_raddr, ask_raddr;

    assign clearing  = (state == S_INIT);
    assign lvl_we    = (state == S_LVL_WRITE);
    assign lvl_waddr = clearing ? clear_addr[LEVEL_AW-1:0] : lvl_addr;
    assign bid_raddr = (state == S_QTY_READ) ? best_bid : lvl_addr;
    assign ask_raddr = (state == S_QTY_READ) ? best_ask : lvl_addr;

    // Read, add or subtract, write: one small step per clock.
    always_ff @(posedge clk) begin
        if (state == S_LVL_CAPTURE) lvl_old <= lvl_buy ? bid_q : ask_q;
        if (state == S_LVL_MATH)    lvl_new <= lvl_add ? lvl_old + lvl_amount
                                                       : lvl_old - lvl_amount;
    end

    ram #(.AW(LEVEL_AW), .DW(32)) bid_ram (
        .clk, .we(clearing || (lvl_we && lvl_buy)), .waddr(lvl_waddr),
        .wdata(clearing ? 32'd0 : lvl_new), .raddr(bid_raddr), .rdata(bid_q));
    ram #(.AW(LEVEL_AW), .DW(32)) ask_ram (
        .clk, .we(clearing || (lvl_we && !lvl_buy)), .waddr(lvl_waddr),
        .wdata(clearing ? 32'd0 : lvl_new), .raddr(ask_raddr), .rdata(ask_q));

    // ---- best price search -------------------------------------------------
    logic [LEVELS-1:0]   bid_map, ask_map;
    logic [LEVEL_AW-1:0] high_bid, low_ask;
    logic                any_bid, any_ask;
    find_best #(.HIGHEST(1'b1)) find_bid (.clk, .map(bid_map), .index(high_bid));
    find_best #(.HIGHEST(1'b0)) find_ask (.clk, .map(ask_map), .index(low_ask));

    // ---- order RAM write (combinational, used in S_INIT and S_CHECK) --------
    always_comb begin
        ord_we    = 1'b0;
        ord_waddr = cur_ref[ORDER_AW-1:0];
        ord_wdata = '0;                             // '0 also means "empty"
        if (state == S_INIT) begin
            ord_we    = 1'b1;
            ord_waddr = clear_addr;
        end else if (state == S_CHECK) begin
            if (cur_op == OP_ADD) begin
                ord_we    = !e_valid;
                ord_wdata = {1'b1, cur_ref[63:ORDER_AW], cur_buy, cur_in_window,
                             cur_level, cur_shares};
            end else begin
                ord_we = hit;
                if (take != e_shares)               // some shares are left
                    ord_wdata = {1'b1, e_tag, e_buy, e_in_window, e_level,
                                 e_shares - take};
            end
        end
    end

    assign ready = (state != S_INIT);

    // ---- the state machine -------------------------------------------------
    always_ff @(posedge clk) begin
        bbo_valid     <= 1'b0;
        err_miss      <= 1'b0;
        err_collision <= 1'b0;
        err_overrun   <= op_valid && (locate == LOCATE) && (state != S_IDLE);

        if (rst) begin
            state       <= S_INIT;
            clear_addr  <= '0;
            bid_map     <= '0;
            ask_map     <= '0;
            bid_present <= 1'b0;
            ask_present <= 1'b0;
            err_overrun <= 1'b0;
        end else begin
            case (state)
                // Block RAM has no reset, so write zero to every slot once.
                S_INIT: begin
                    clear_addr <= clear_addr + 1'b1;
                    if (&clear_addr) state <= S_IDLE;
                end

                S_IDLE: if (op_valid && op != OP_NONE && locate == LOCATE) begin
                    cur_op      <= op;
                    cur_ref     <= ref_num;
                    cur_new_ref <= new_ref;
                    cur_buy     <= is_buy;
                    cur_shares  <= shares;
                    cur_price   <= price;
                    add_pending <= (op == OP_REPLACE);
                    state       <= S_LOOKUP;
                end

                // Order RAM is reading cur_ref; work out the level meanwhile.
                S_LOOKUP: begin
                    cur_level     <= product[19 +: LEVEL_AW];
                    cur_in_window <= in_window;
                    state         <= S_CAPTURE;
                end

                S_CAPTURE: state <= S_CHECK;

                S_CHECK: begin
                    if (cur_op == OP_ADD) begin
                        lvl_buy       <= cur_buy;
                        lvl_add       <= 1'b1;
                        lvl_addr      <= cur_level;
                        lvl_amount    <= cur_shares;
                        err_collision <= e_valid;
                        state <= (!e_valid && cur_in_window) ? S_LVL_READ : S_GROUP;
                    end else begin
                        lvl_buy    <= e_buy;
                        lvl_add    <= 1'b0;
                        lvl_addr   <= e_level;
                        lvl_amount <= take;
                        err_miss   <= !hit;
                        if (!hit)             state <= S_GROUP;
                        else if (e_in_window) state <= S_LVL_READ;
                        else if (add_pending) state <= S_LOOKUP;
                        else                  state <= S_GROUP;
                        // Replace = delete the old order, then loop back and
                        // add the new one. The new order keeps the old side.
                        if (hit && add_pending) begin
                            cur_buy <= e_buy;
                            cur_ref <= cur_new_ref;
                            cur_op  <= OP_ADD;
                            if (!e_in_window) add_pending <= 1'b0;
                        end
                    end
                end

                S_LVL_READ:    state <= S_LVL_CAPTURE;  // level RAM is reading
                S_LVL_CAPTURE: state <= S_LVL_MATH;
                S_LVL_MATH:    state <= S_LVL_WRITE;

                S_LVL_WRITE: begin                  // lvl_new is being written
                    if (lvl_buy) bid_map[lvl_addr] <= (lvl_new != 0);
                    else         ask_map[lvl_addr] <= (lvl_new != 0);
                    add_pending <= 1'b0;
                    state       <= add_pending ? S_LOOKUP : S_GROUP;
                end

                S_GROUP: state <= S_BEST;   // find_best is picking the group

                S_BEST: begin
                    best_bid <= high_bid;
                    best_ask <= low_ask;
                    any_bid  <= |bid_map;
                    any_ask  <= |ask_map;
                    state    <= S_QTY_READ;
                end

                S_QTY_READ: state <= S_PUBLISH;     // level RAMs are reading

                default: begin                      // S_PUBLISH
                    bbo_valid   <= 1'b1;
                    bid_present <= any_bid;
                    bid_price   <= any_bid ? BASE_PRICE + best_bid * TICK : '0;
                    bid_shares  <= any_bid ? bid_q : '0;
                    ask_present <= any_ask;
                    ask_price   <= any_ask ? BASE_PRICE + best_ask * TICK : '0;
                    ask_shares  <= any_ask ? ask_q : '0;
                    state       <= S_IDLE;
                end
            endcase
        end
    end
endmodule
