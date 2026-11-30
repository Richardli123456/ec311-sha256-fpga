`timescale 1ns/1ps
// 8-N-1, LSB first. valid and frame_error are mutually exclusive one-clock pulses.
module uart_rx #(parameter integer CLKS_PER_BIT = 868) (
    input  wire       clk,
    input  wire       reset,
    input  wire       rx,
    output reg  [7:0] data,
    output reg        valid,
    output reg        frame_error
);
    localparam [2:0] IDLE = 0, START_BIT = 1, DATA_BITS = 2, STOP_BIT = 3, WAIT_HIGH = 4;
    localparam integer COUNT_BITS = (CLKS_PER_BIT > 2) ? $clog2(CLKS_PER_BIT) : 1;
    localparam integer HALF_BIT = CLKS_PER_BIT / 2;

    (* ASYNC_REG = "TRUE" *) reg rx_meta = 1'b1, rx_sync = 1'b1;
    reg [2:0] state;
    reg [COUNT_BITS-1:0] ticks_left;
    reg [2:0] bit_index;
    reg [7:0] shift_byte;

    always @(posedge clk) begin
        rx_meta <= rx;
        rx_sync <= rx_meta;
    end

    always @(posedge clk) begin
        valid <= 1'b0;
        frame_error <= 1'b0;
        if (reset) begin
            state <= IDLE;
            ticks_left <= 0;
            bit_index <= 0;
            shift_byte <= 0;
            data <= 0;
        end else begin
            case (state)
                IDLE: if (!rx_sync) begin
                    ticks_left <= HALF_BIT-1;
                    state <= START_BIT;
                end
                START_BIT: if (ticks_left != 0)
                    ticks_left <= ticks_left - 1'b1;
                else if (rx_sync)
                    state <= IDLE; // Reject a short low pulse.
                else begin
                    ticks_left <= CLKS_PER_BIT-1;
                    bit_index <= 0;
                    state <= DATA_BITS;
                end
                DATA_BITS: if (ticks_left != 0)
                    ticks_left <= ticks_left - 1'b1;
                else begin
                    shift_byte[bit_index] <= rx_sync;
                    ticks_left <= CLKS_PER_BIT-1;
                    if (bit_index == 7)
                        state <= STOP_BIT;
                    else
                        bit_index <= bit_index + 1'b1;
                end
                STOP_BIT: if (ticks_left != 0)
                    ticks_left <= ticks_left - 1'b1;
                else if (rx_sync) begin
                    data <= shift_byte;
                    valid <= 1'b1;
                    state <= IDLE;
                end else begin
                    frame_error <= 1'b1;
                    state <= WAIT_HIGH; // A sustained break produces one error.
                end
                WAIT_HIGH: if (rx_sync) state <= IDLE;
                default: state <= IDLE;
            endcase
        end
    end
endmodule
