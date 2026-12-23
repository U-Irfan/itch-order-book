// Shared names used by the parser and the order book.
package itch_pkg;
    typedef enum logic [2:0] {
        OP_NONE    = 3'd0,
        OP_ADD     = 3'd1,  // A, F : new order joins the book
        OP_REDUCE  = 3'd2,  // E, C, X : order loses some shares
        OP_DELETE  = 3'd3,  // D : order removed completely
        OP_REPLACE = 3'd4   // U : old order removed, new one added, same side
    } op_t;
endpackage
