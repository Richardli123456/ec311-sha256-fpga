`timescale 1ns/1ps

module tb_io;
    localparam CLKS_PER_BIT = 868; // Production divider at 100 MHz
    reg clk = 0, reset = 1, rx = 1, start = 0;
    reg [7:0] tx_data = 0;
    reg [31:0] word_data = 32'h76543210;
    wire valid, frame_error, tx, busy;
    wire [7:0] rx_data, an;
    wire [6:0] seg;
    reg [7:0] received_bytes [0:3];
    integer received_count = 0, error_count = 0, checks = 0;

    always #5 clk = !clk;
    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) receiver (
        .clk(clk), .reset(reset), .rx(rx), .data(rx_data),
        .valid(valid), .frame_error(frame_error)
    );
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) transmitter (
        .clk(clk), .reset(reset), .data(tx_data), .start(start), .tx(tx), .busy(busy)
    );
    digest_display #(.SCAN_BITS(3)) display (
        .clk(clk), .word(word_data), .seg(seg), .an(an)
    );

    always @(negedge clk) begin
        if (valid) begin
            if (received_count < 4) received_bytes[received_count] = rx_data;
            received_count = received_count + 1;
        end
        if (frame_error) error_count = error_count + 1;
    end

    task automatic check(input logic condition, input string message);
        checks++;
        if (condition !== 1'b1) $fatal(1, "tb_io failed at %0t: %s", $time, message);
    endtask

    // Drive the wire independently of the DUT's UART transmit timing.
    task automatic drive_bit(input logic level, input int ticks);
        @(negedge clk);
        rx <= level;
        repeat (ticks - 1) @(negedge clk);
    endtask

    task automatic send_byte(input logic [7:0] value, input logic stop_level, input int ticks);
        drive_bit(0, ticks);
        for (int bit_index = 0; bit_index < 8; bit_index++)
            drive_bit(value[bit_index], ticks);
        drive_bit(stop_level, ticks);
    endtask

    // Set bits in this independent mask indicate physically lit A..G segments.
    localparam logic [6:0] LIT [0:15] = '{
        7'h3f,7'h06,7'h5b,7'h4f,7'h66,7'h6d,7'h7d,7'h07,
        7'h7f,7'h6f,7'h77,7'h7c,7'h39,7'h5e,7'h79,7'h71
    };

    task automatic check_page(input logic [31:0] expected);
        logic [7:0] seen;
        int position;
        seen = 0;
        word_data <= expected;
        repeat (8) begin
            @(negedge clk);
            check($onehot(~an), "exactly one anode must be active");
            for (position = 0; position < 8; position++) begin
                if (!an[position]) begin
                    seen[position] = 1;
                    check(~seg == LIT[expected[4*position +: 4]], "glyph or digit order");
                end
            end
        end
        check(seen == 8'hff, "all eight digit positions visited");
    endtask

    logic [9:0] frame;
    initial begin
        repeat (3) @(negedge clk);
        reset <= 0;
        check_page(32'h76543210);
        check_page(32'hfedcba98);

        @(negedge clk);
        tx_data <= 8'h96;
        start <= 1;
        @(posedge clk);
        #1;
        check(busy && !tx, "start accepted immediately");
        @(negedge clk);
        start <= 0;
        tx_data <= 8'h5a; // Data must already be latched.
        frame = {1'b1, 8'h96, 1'b0};
        for (int bit_index = 0; bit_index < 10; bit_index++) begin
            check(busy && tx == frame[bit_index], "TX beginning of bit");
            repeat (CLKS_PER_BIT - 1) @(negedge clk);
            check(busy && tx == frame[bit_index], "TX end of bit");
            @(negedge clk);
        end
        check(!busy && tx, "TX idle after complete stop bit");

        drive_bit(0, 10);
        drive_bit(1, CLKS_PER_BIT);
        check(received_count == 0 && error_count == 0, "short start glitch");
        send_byte(8'h81, 1, CLKS_PER_BIT);
        send_byte(8'h3c, 1, CLKS_PER_BIT);
        send_byte(8'h07, 1, CLKS_PER_BIT + 15);
        check(received_count == 3 && error_count == 0, "back-to-back bytes");
        check({received_bytes[0],received_bytes[1],received_bytes[2]} == 24'h813c07,
              "wire bit order and slower sender");
        send_byte(8'h43, 0, CLKS_PER_BIT - 15);
        drive_bit(0, 15*CLKS_PER_BIT);
        drive_bit(1, CLKS_PER_BIT);
        check(received_count == 3 && error_count == 1, "single framing error during a break");
        send_byte(8'hcc, 1, CLKS_PER_BIT - 15);
        check(received_count == 4 && received_bytes[3] == 8'hcc && error_count == 1,
              "valid byte after break from a faster sender");
        $display("PASS tb_io: %0d checks (115200 8-N-1 and sixteen display glyphs)", checks);
        $finish;
    end
endmodule
