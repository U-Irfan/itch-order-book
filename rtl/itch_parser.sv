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

    // Control: where are we in the stream?
    always_ff @(posedge clk) begin
        op_valid   <= 1'b0;             // default, so pulses last one clock
        err_length <= 1'b0;
        if (rst) begin
            state <= LEN_HI;
            idx   <= '0;
        end else if (in_valid) begin
            case (state)
                LEN_HI: begin
                    len[15:8] <= in_data;
                    state     <= LEN_LO;
                end
                LEN_LO: begin
                    len[7:0] <= in_data;
                    idx      <= '0;
                    state    <= ({len[15:8], in_data} == 16'd0) ? LEN_HI : BODY;
                end
                default: begin          // BODY
                    idx <= idx + 16'd1;
                    if (last_byte) begin
                        state <= LEN_HI;
                        if (dec_op != OP_NONE) begin
                            if (len == dec_len) op_valid   <= 1'b1;
                            else                err_length <= 1'b1;
                        end
                    end
                end
            endcase
        end
    end

    // Data: shift each byte into the field it belongs to. The most significant
    // byte arrives first, so "shift left 8 and add" rebuilds the number.
    always_ff @(posedge clk) begin
        if (in_valid && state == BODY) begin
            if (idx == 0) begin
                msg_type <= in_data;
                op       <= dec_op;
            end
            if (idx inside {[1:2]})   locate  <= {locate[7:0],   in_data};
            if (idx inside {[11:18]}) ref_num <= {ref_num[55:0], in_data};

            case (msg_type)
                "A", "F": begin
                    if (idx == 19)            is_buy <= (in_data == "B");
                    if (idx inside {[20:23]}) shares <= {shares[23:0], in_data};
                    if (idx inside {[32:35]}) price  <= {price[23:0],  in_data};
                end
                "E", "C", "X": begin
                    if (idx inside {[19:22]}) shares <= {shares[23:0], in_data};
                end
                "U": begin
                    if (idx inside {[19:26]}) new_ref <= {new_ref[55:0], in_data};
                    if (idx inside {[27:30]}) shares  <= {shares[23:0],  in_data};
                    if (idx inside {[31:34]}) price   <= {price[23:0],   in_data};
                end
                default: ;
            endcase
        end
    end
endmodule
