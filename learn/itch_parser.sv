// Turns a stream of bytes (one per clock) into decoded order operations.
//
// Input framing: 2-byte big-endian length, then that many message bytes.
// Output: op_valid is 1 for exactly one clock, the clock after the last byte.
module itch_parser
    import itch_pkg::*;
(
    input  logic        clk,
    input  logic        rst,

    input  logic        in_valid,   // 1 = in_data holds a byte this clock
    input  logic [7:0]  in_data,

    output logic        op_valid,
    output op_t         op,
    output logic [15:0] locate,     // which stock
    output logic [63:0] ref_num,    // order id
    output logic [63:0] new_ref,    // replacement order id (OP_REPLACE only)
    output logic        is_buy,     // OP_ADD only
    output logic [31:0] shares,
    output logic [31:0] price,      // dollars * 10000
    output logic        err_length  // 1-clock pulse: length wrong for this type
);
    typedef enum logic [1:0] {LEN_HI, LEN_LO, BODY} state_t;
    state_t      state;
    logic [15:0] len;       // message length from the header
    logic [15:0] idx;       // position of the current byte in the message
    logic [7:0]  msg_type;

    // Byte 0 is the type, so on byte 0 we must use in_data directly:
    // the msg_type register only updates at the end of this clock.
    logic [7:0] cur_type;
    assign cur_type = (idx == 0) ? in_data : msg_type;

    // Combinational lookup: type -> operation and the length it must have.
    op_t         dec_op;
    logic [15:0] dec_len;
    always_comb begin
        case (cur_type)
            "A":     begin dec_op = OP_ADD;     dec_len = 16'd36; end
            "F":     begin dec_op = OP_ADD;     dec_len = 16'd40; end
            "E":     begin dec_op = OP_REDUCE;  dec_len = 16'd31; end
            "C":     begin dec_op = OP_REDUCE;  dec_len = 16'd36; end
            "X":     begin dec_op = OP_REDUCE;  dec_len = 16'd23; end
            "D":     begin dec_op = OP_DELETE;  dec_len = 16'd19; end
            "U":     begin dec_op = OP_REPLACE; dec_len = 16'd35; end
            default: begin dec_op = OP_NONE;    dec_len = 16'd0;  end
        endcase
    end

    logic last_byte;
    assign last_byte = (idx == len - 16'd1);

    // TODO 1, control: a state machine that moves only when in_valid is 1.
    //   LEN_HI: store the high length byte, go to LEN_LO
    //   LEN_LO: store the low byte, set idx to 0, go to BODY (or LEN_HI if zero)
    //   BODY:   idx + 1; on last_byte go to LEN_HI and pulse op_valid if the
    //           type is known and len == dec_len, or err_length if len is wrong
    //   Remember: op_valid and err_length must be 0 on every other clock.

    // TODO 2, data: in BODY, store the type on byte 0, and shift each field's
    //   bytes in. Byte positions (first byte is 0):
    //     all types    locate 1-2, ref_num 11-18
    //     A, F         side 19, shares 20-23, price 32-35
    //     E, C, X      shares 19-22
    //     U            new_ref 19-26, shares 27-30, price 31-34

    // Placeholders: delete these.
    always_comb begin
        state = LEN_HI; len = '0; idx = '0; msg_type = '0;
        op_valid = 1'b0; err_length = 1'b0; op = OP_NONE; locate = '0;
        ref_num = '0; new_ref = '0; is_buy = 1'b0; shares = '0; price = '0;
    end
endmodule
