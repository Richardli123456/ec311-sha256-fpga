`timescale 1ns/1ps

// Transaction controller for the Nexys front panel and USB-UART.
module sha256_controller (
    input clk, reset, echo_mode, demo_press,
    input [7:0] rx_byte,
    input rx_valid, rx_error, tx_busy,
    output reg [7:0] tx_byte,
    output reg tx_start,
    output reg [255:0] displayed_digest,
    output busy,
    output reg result_valid, demo_match
);
    localparam IDLE=0, LEN_HI=1, LEN_LO=2, PAYLOAD=3, DEMO=4,
               WAIT_HASH=5, SEND_HASH=6, SEND_ERROR=7;
    localparam [255:0] ABC_HASH =
        256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad;
    reg [2:0] state;
    reg [15:0] length, remaining;
    reg hash_start, abort_hash, fixed_demo;
    reg [1:0] demo_index;
    reg [7:0] buffered_byte, echo_byte;
    reg byte_pending, echo_pending;
    reg [6:0] response_index;
    reg [255:0] response_shift;
    wire [3:0] nibble = response_shift[255:252];
    wire [7:0] demo_byte = (demo_index == 0) ? 8'h61 :
                           (demo_index == 1) ? 8'h62 : 8'h63;
    wire data_ready, hash_done;
    wire [255:0] hash_digest;
    wire data_valid = (state == DEMO) || (state == PAYLOAD && byte_pending);
    sha256_stream engine (
        .clk(clk), .reset(reset || abort_hash), .start(hash_start), .length(length),
        .data(state == DEMO ? demo_byte : buffered_byte),
        .data_valid(data_valid), .data_ready(data_ready),
        .digest(hash_digest), .done(hash_done)
    );
    assign busy = state != IDLE || tx_busy || echo_pending;

    always @* begin
        tx_start = 0;
        tx_byte = 0;
        if (!tx_busy) begin
            case (state)
                IDLE: if (echo_pending) begin
                    tx_start = 1;
                    tx_byte = echo_byte;
                end
                SEND_HASH: begin
                    tx_start = 1;
                    if (response_index < 64)
                        tx_byte = (nibble < 10) ? 8'h30 + nibble : 8'h57 + nibble;
                    else
                        tx_byte = (response_index == 64) ? 8'h0d : 8'h0a;
                end
                SEND_ERROR: begin
                    tx_start = 1;
                    case (response_index)
                        0: tx_byte = "E";
                        1,2: tx_byte = "R";
                        3: tx_byte = 8'h0d;
                        default: tx_byte = 8'h0a;
                    endcase
                end
                default: ;
            endcase
        end
    end

    always @(posedge clk) begin
        hash_start <= 0;
        abort_hash <= 0;
        if (reset) begin
            state <= IDLE;
            length <= 0;
            remaining <= 0;
            demo_index <= 0;
            byte_pending <= 0;
            echo_pending <= 0;
            response_index <= 0;
            fixed_demo <= 0;
            displayed_digest <= 0;
            result_valid <= 0;
            demo_match <= 0;
        end else if ((rx_error && (state == LEN_HI || state == LEN_LO || state == PAYLOAD)) ||
                     (state == PAYLOAD && rx_valid && byte_pending && !data_ready)) begin
            // Bad frame or buffer overflow: discard this transaction and restart the core.
            abort_hash <= 1;
            byte_pending <= 0;
            state <= SEND_ERROR;
            response_index <= 0;
        end else begin
            case (state)
                IDLE: begin
                    if (tx_start)
                        echo_pending <= 0;
                    if (echo_mode) begin
                        if (rx_valid) begin
                            echo_byte <= rx_byte;
                            echo_pending <= 1;
                        end
                    end else if (rx_valid) begin
                        fixed_demo <= 0;
                        if (rx_byte == "H")
                            state <= LEN_HI;
                        else begin
                            state <= SEND_ERROR;
                            response_index <= 0;
                        end
                    end else if (demo_press) begin
                        fixed_demo <= 1;
                        length <= 3;
                        demo_index <= 0;
                        hash_start <= 1;
                        state <= DEMO;
                        result_valid <= 0;
                        demo_match <= 0;
                    end
                end
                LEN_HI: if (rx_valid) begin
                    length[15:8] <= rx_byte;
                    state <= LEN_LO;
                end
                LEN_LO: if (rx_valid) begin
                    length[7:0] <= rx_byte;
                    remaining <= {length[15:8],rx_byte};
                    state <= ({length[15:8],rx_byte} == 0) ? WAIT_HASH : PAYLOAD;
                    byte_pending <= 0;
                    result_valid <= 0;
                    demo_match <= 0;
                    hash_start <= 1;
                end
                PAYLOAD: begin
                    if (byte_pending && data_ready) begin
                        byte_pending <= 0;
                        remaining <= remaining - 1'b1;
                        if (remaining == 1)
                            state <= WAIT_HASH;
                    end
                    if (rx_valid) begin
                        buffered_byte <= rx_byte;
                        byte_pending <= 1;
                    end
                end
                DEMO: if (data_ready) begin
                    if (demo_index == 2)
                        state <= WAIT_HASH;
                    else
                        demo_index <= demo_index + 1'b1;
                end
                WAIT_HASH: if (hash_done) begin
                    displayed_digest <= hash_digest;
                    result_valid <= 1;
                    demo_match <= fixed_demo && (hash_digest == ABC_HASH);
                    if (fixed_demo)
                        state <= IDLE;
                    else begin
                        response_shift <= hash_digest;
                        response_index <= 0;
                        state <= SEND_HASH;
                    end
                end
                SEND_HASH, SEND_ERROR: if (tx_start) begin
                    if (state == SEND_HASH)
                        response_shift <= {response_shift[251:0],4'b0};
                    if ((state == SEND_HASH && response_index == 65) ||
                        (state == SEND_ERROR && response_index == 4))
                        state <= IDLE;
                    else
                        response_index <= response_index + 1'b1;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
