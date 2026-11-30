`timescale 1ns/1ps

module sha256_top #(
    parameter CLKS_PER_BIT = 868,        // 100 MHz / 115200 baud
    parameter BUTTON_BITS = 20,         // about 10.5 ms at 100 MHz
    parameter SCAN_BITS = 17
) (
    input clk,
    input btnC,
    input btnU,
    input sw_echo,
    input [2:0] sw_page,
    input rx,
    output tx,
    output [6:0] seg,
    output [7:0] an,
    output [3:0] led
);
    // The configuration bitstream initializes the reset synchronizer asserted.
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_sync = 2'b11;
    (* ASYNC_REG = "TRUE" *) reg [1:0] button_sync = 0;
    (* ASYNC_REG = "TRUE" *) reg [1:0] echo_sync = 0;
    (* ASYNC_REG = "TRUE" *) reg [2:0] page_meta = 0, page_sync = 0;
    always @(posedge clk) begin
        reset_sync <= {reset_sync[0], btnC};
        button_sync <= {button_sync[0], btnU};
        echo_sync <= {echo_sync[0], sw_echo};
        page_meta <= sw_page;
        page_sync <= page_meta;
    end
    wire reset = reset_sync[1];

    reg [BUTTON_BITS-1:0] debounce_count;
    reg button_level;
    reg demo_press;
    always @(posedge clk) begin
        demo_press <= 1'b0;
        if (reset) begin
            debounce_count <= 0;
            button_level <= 0;
        end else if (button_sync[1] == button_level) begin
            debounce_count <= 0;
        end else if (&debounce_count) begin
            button_level <= button_sync[1];
            demo_press <= button_sync[1];
            debounce_count <= 0;
        end else begin
            debounce_count <= debounce_count + 1'b1;
        end
    end

    wire [7:0] rx_byte, tx_byte;
    wire rx_valid, rx_error, tx_start, tx_busy;
    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) receiver (
        .clk(clk), .reset(reset), .rx(rx), .data(rx_byte),
        .valid(rx_valid), .frame_error(rx_error)
    );
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) transmitter (
        .clk(clk), .reset(reset), .data(tx_byte), .start(tx_start),
        .tx(tx), .busy(tx_busy)
    );

    wire [255:0] displayed_digest;
    wire busy, result_valid, demo_match;
    sha256_controller controller (
        .clk(clk), .reset(reset), .echo_mode(echo_sync[1]), .demo_press(demo_press),
        .rx_byte(rx_byte), .rx_valid(rx_valid), .rx_error(rx_error),
        .tx_byte(tx_byte), .tx_start(tx_start), .tx_busy(tx_busy),
        .displayed_digest(displayed_digest), .busy(busy),
        .result_valid(result_valid), .demo_match(demo_match)
    );

    // Page zero is H0 (the leftmost eight hex characters).
    wire [31:0] display_word = displayed_digest[(7-page_sync)*32 +: 32];
    digest_display #(.SCAN_BITS(SCAN_BITS)) display (
        .clk(clk), .word(display_word), .seg(seg), .an(an)
    );
    assign led = {echo_sync[1], demo_match, result_valid, busy};
endmodule
