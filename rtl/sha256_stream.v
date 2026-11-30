`timescale 1ns/1ps
// Start a new message with its byte length. A data byte transfers on any
// rising edge with data_valid && data_ready. Bytes arrive in message order.
module sha256_stream(
    input  wire         clk,
    input  wire         reset,
    input  wire         start,
    input  wire [15:0]  length,
    input  wire [7:0]   data,
    input  wire         data_valid,
    output wire         data_ready,
    output wire [255:0] digest,
    output reg          done
);
    localparam [2:0] IDLE=0, PAYLOAD=1, PAD_MARK=2, PAD_ZERO=3,
                     PAD_LENGTH=4, LAUNCH=5, WAIT_CORE=6;
    reg [2:0] state, after_block;
    reg [15:0] message_length, remaining;
    reg [5:0] byte_index;
    reg [511:0] block_buffer;
    reg first_block;
    wire core_done;

    assign data_ready = state == PAYLOAD;
    wire append_byte = (data_ready && data_valid) || state == PAD_MARK ||
                       state == PAD_ZERO || state == PAD_LENGTH;

    // For up to 65535 input bytes, the bit length fits in the low 19 bits
    // of the 64-bit big-endian length field. Byte 56 is its most significant.
    reg [7:0] next_byte;
    always @* begin
        next_byte = 8'h00;
        case (state)
            PAYLOAD: next_byte = data;
            PAD_MARK: next_byte = 8'h80;
            PAD_LENGTH: case (byte_index)
                61: next_byte = {5'b0, message_length[15:13]};
                62: next_byte = message_length[12:5];
                63: next_byte = {message_length[4:0], 3'b0};
                default: next_byte = 8'h00;
            endcase
            default: next_byte = 8'h00;
        endcase
    end

    sha256_core core(
        .clk(clk), .reset(reset), .start(state == LAUNCH),
        .first_block(first_block), .block(block_buffer),
        .digest(digest), .done(core_done)
    );

    // All 64 bytes are overwritten before each launch. This buffer needs
    // no reset; its live contents are consumed only in LAUNCH.
    always @(posedge clk)
        if (append_byte)
            block_buffer <= {block_buffer[503:0], next_byte};

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            done <= 1'b0;
        end else begin
            done <= 1'b0;
            if (append_byte)
                byte_index <= byte_index + 1'b1;
            case (state)
                IDLE: if (start) begin
                    message_length <= length;
                    remaining <= length;
                    first_block <= 1'b1;
                    byte_index <= 0;
                    state <= length == 0 ? PAD_MARK : PAYLOAD;
                end
                PAYLOAD: if (data_valid) begin
                    remaining <= remaining - 1'b1;
                    if (byte_index == 63) begin
                        after_block <= remaining == 1 ? PAD_MARK : PAYLOAD;
                        state <= LAUNCH;
                    end else if (remaining == 1)
                        state <= PAD_MARK;
                end
                PAD_MARK: begin
                    if (byte_index == 63) begin
                        after_block <= PAD_ZERO;
                        state <= LAUNCH;
                    end else
                        state <= byte_index == 55 ? PAD_LENGTH : PAD_ZERO;
                end
                PAD_ZERO: begin
                    if (byte_index == 63) begin
                        after_block <= PAD_ZERO;
                        state <= LAUNCH;
                    end else if (byte_index == 55)
                        state <= PAD_LENGTH;
                end
                PAD_LENGTH: if (byte_index == 63) begin
                    after_block <= IDLE;
                    state <= LAUNCH;
                end
                LAUNCH: state <= WAIT_CORE;
                WAIT_CORE: if (core_done) begin
                    first_block <= 1'b0;
                    done <= after_block == IDLE;
                    state <= after_block;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
