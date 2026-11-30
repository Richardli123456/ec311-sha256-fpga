`timescale 1ns/1ps
// Capture one byte on start while idle; busy spans the complete 8-N-1 frame.
module uart_tx #(parameter integer CLKS_PER_BIT = 868) (
    input  wire       clk,
    input  wire       reset,
    input  wire [7:0] data,
    input  wire       start,
    output reg        tx,
    output reg        busy
);
    localparam integer COUNT_BITS = (CLKS_PER_BIT > 2) ? $clog2(CLKS_PER_BIT) : 1;
    reg [COUNT_BITS-1:0] ticks_left;
    reg [3:0] bits_left;
    reg [8:0] shift_frame;

    always @(posedge clk) begin
        if (reset) begin
            tx <= 1'b1;
            busy <= 1'b0;
            ticks_left <= 0;
            bits_left <= 0;
            shift_frame <= 0;
        end else if (!busy) begin
            if (start) begin
                tx <= 1'b0; // Start bit; send the captured data and stop bit next.
                busy <= 1'b1;
                shift_frame <= {1'b1, data};
                bits_left <= 9;
                ticks_left <= CLKS_PER_BIT-1;
            end
        end else if (ticks_left != 0) begin
            ticks_left <= ticks_left - 1'b1;
        end else if (bits_left != 0) begin
            tx <= shift_frame[0];
            shift_frame <= {1'b1, shift_frame[8:1]};
            ticks_left <= CLKS_PER_BIT-1;
            bits_left <= bits_left - 1'b1;
        end else begin
            busy <= 1'b0;
        end
    end
endmodule
