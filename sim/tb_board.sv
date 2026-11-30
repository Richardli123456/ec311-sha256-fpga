`timescale 1ns/1ps
// Exercise the board through its pins. The host UART below is independent of
// the DUT UART; it drives and samples standard 8-N-1 frames on a 10 ns clock.
module tb_board;
    localparam integer CLKS_PER_BIT = 40;
    localparam integer BIT_NS = 10 * CLKS_PER_BIT;
    localparam [255:0] EMPTY_HASH =
        256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855;
    localparam [255:0] ABC_HASH =
        256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad;

    reg clk = 0;
    always #5 clk = ~clk;
    reg btnC = 1, btnU = 0, sw_echo = 0, rx = 1;
    reg [2:0] sw_page = 0;
    wire tx;
    wire [6:0] seg;
    wire [7:0] an;
    wire [3:0] led;

    sha256_top #(.CLKS_PER_BIT(CLKS_PER_BIT), .BUTTON_BITS(3), .SCAN_BITS(5)) dut (
        .clk(clk), .btnC(btnC), .btnU(btnU), .sw_echo(sw_echo), .sw_page(sw_page),
        .rx(rx), .tx(tx), .seg(seg), .an(an), .led(led)
    );

    // Capture independently of stimulus. Echo and error replies may start
    // before the host has finished driving the stop bit of the last request.
    reg [7:0] captured [0:2047];
    integer received = 0, consumed = 0;
    integer bit_index;
    reg [7:0] sampled;
    initial forever begin
        @(negedge tx);
        #(BIT_NS/2);
        if (tx !== 1'b0) $fatal(1, "TX start bit too short");
        for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
            #BIT_NS;
            sampled[bit_index] = tx;
        end
        #BIT_NS;
        if (tx !== 1'b1) $fatal(1, "TX stop bit missing after byte %02h", sampled);
        if (received >= 2048) $fatal(1, "Unexpected TX data overflow");
        captured[received] = sampled;
        received = received + 1;
    end

    task automatic send_frame(input [7:0] value, input good_stop);
        integer i;
        begin
            rx = 0;
            #BIT_NS;
            for (i = 0; i < 8; i = i + 1) begin
                rx = value[i];
                #BIT_NS;
            end
            rx = good_stop;
            #BIT_NS;
            rx = 1;
        end
    endtask

    task automatic send_byte(input [7:0] value);
        send_frame(value, 1'b1);
    endtask

    task automatic expect_byte(input [7:0] value);
        begin
            wait (received > consumed);
            if (captured[consumed] !== value)
                $fatal(1, "TX byte %0d: expected %02h, got %02h", consumed, value, captured[consumed]);
            consumed = consumed + 1;
        end
    endtask

    task automatic send_header(input [15:0] length);
        begin
            send_byte("H");
            send_byte(length[15:8]);
            send_byte(length[7:0]);
        end
    endtask

    task automatic expect_error;
        begin
            expect_byte("E");
            expect_byte("R");
            expect_byte("R");
            expect_byte(8'h0d);
            expect_byte(8'h0a);
            #BIT_NS;
        end
    endtask

    integer digest_count = 0;
    task automatic expect_digest(input [255:0] expected);
        integer i;
        reg [3:0] digit;
        begin
            for (i = 63; i >= 0; i = i - 1) begin
                digit = expected[4*i +: 4];
                expect_byte(digit < 10 ? "0" + digit : "a" + (digit - 10));
            end
            expect_byte(8'h0d);
            expect_byte(8'h0a);
            #BIT_NS;
            if (led !== 4'b0010) $fatal(1, "Expected valid normal result, got LEDs %b", led);
            digest_count = digest_count + 1;
        end
    endtask

    task automatic check_pattern(input integer length, input [255:0] expected);
        integer i;
        begin
            send_header(length);
            for (i = 0; i < length; i = i + 1)
                send_byte((37*i + 11) & 255);
            expect_digest(expected);
        end
    endtask

    task automatic press_reset;
        begin
            btnC = 1;
            repeat (8) @(negedge clk);
            btnC = 0;
            repeat (8) @(negedge clk);
            if (led !== 0 || tx !== 1) $fatal(1, "Reset left LEDs %b or TX %b active", led, tx);
        end
    endtask

    // Decode the physical segment outputs {g,f,e,d,c,b,a}, active low.
    function automatic [3:0] decode_segments(input [6:0] pattern);
        case (~pattern)
            7'h3f: decode_segments = 0;    7'h06: decode_segments = 1;
            7'h5b: decode_segments = 2;    7'h4f: decode_segments = 3;
            7'h66: decode_segments = 4;    7'h6d: decode_segments = 5;
            7'h7d: decode_segments = 6;    7'h07: decode_segments = 7;
            7'h7f: decode_segments = 8;    7'h6f: decode_segments = 9;
            7'h77: decode_segments = 10;   7'h7c: decode_segments = 11;
            7'h39: decode_segments = 12;   7'h5e: decode_segments = 13;
            7'h79: decode_segments = 14;   7'h71: decode_segments = 15;
            default: decode_segments = 4'hx;
        endcase
    endfunction

    task automatic check_page(input [2:0] page);
        integer digit;
        reg [31:0] decoded;
        reg [7:0] seen;
        begin
            sw_page = page;
            repeat (5) @(negedge clk); // Allow synchronized switches and display to settle.
            seen = 0;
            decoded = 32'hxxxxxxxx;
            repeat (32) begin
                @(negedge clk);
                if ($onehot(~an) !== 1'b1) $fatal(1, "Invalid active anodes %b", an);
                for (digit = 0; digit < 8; digit = digit + 1)
                    if (!an[digit]) begin
                        decoded[4*digit +: 4] = decode_segments(seg);
                        seen[digit] = 1;
                    end
            end
            if (seen !== 8'hff || decoded !== ABC_HASH[255 - 32*page -: 32])
                $fatal(1, "Page %0d decoded %h, scanned anodes %b", page, decoded, seen);
        end
    endtask

    integer page;
    initial begin
        press_reset();

        // Echo consecutive frames in both directions without host pacing.
        sw_echo = 1;
        repeat (5) @(negedge clk);
        if (led[3] !== 1) $fatal(1, "Echo mode indicator");
        send_byte(8'h00); send_byte(8'hff); send_byte("H");
        send_byte(8'h0a); send_byte(8'h81); send_byte(8'h55);
        expect_byte(8'h00); expect_byte(8'hff); expect_byte("H");
        expect_byte(8'h0a); expect_byte(8'h81); expect_byte(8'h55);
        #BIT_NS;
        sw_echo = 0;
        repeat (5) @(negedge clk);

        // Recover from an unknown opcode, a malformed stop inside a payload,
        // and a user reset halfway through a message.
        send_byte("?");
        expect_error();
        send_header(4);
        send_byte(8'haa);
        send_frame(8'hff, 1'b0);
        expect_error();
        send_header(100);
        send_byte("x");
        if (led[0] !== 1) $fatal(1, "Not busy during partial request");
        press_reset();

        check_pattern(0, EMPTY_HASH);
        send_header(3); send_byte("a"); send_byte("b"); send_byte("c");
        expect_digest(ABC_HASH);
        // Reserved protocol bytes, controls, zero, 0xff and high-bit values.
        send_header(9);
        send_byte(8'h00); send_byte(8'h48); send_byte(8'h0d);
        send_byte(8'h0a); send_byte(8'hff); send_byte(8'h80);
        send_byte(8'h7f); send_byte(8'h11); send_byte(8'h13);
        expect_digest(256'h1e215ecf3cd5805d7061fb3e37de49f70a3e425f76b335e34d7f8f720058ce7a);

        // Fixed oracles from Python hashlib over bytes((37*i+11)&255).
        check_pattern(55,  256'h2900465fcb533e05a158fd2b3be0e5e3b03740d83060aa3580e0d98a96bf2384);
        check_pattern(56,  256'h31454ff48ef36af2f08fd511bdc37d9d5855ac23e992e5ff5445cb6b7674a674);
        check_pattern(63,  256'h5f6401b96532c36de4e65beec0409b69b1d181864c8009b7a04f43e5d56350d1);
        check_pattern(64,  256'h94eb5de4943613fd048dc93393ab06877405faa39c11f53e9386083339833e7e);
        check_pattern(65,  256'hfc518669b6eb4b4dd91827ecacef86689c725bd5bab888fd3b26dbb196eec954);
        check_pattern(300, 256'h9b854f0a59eabeac0b0ecaee1f5cd7ab3bfbc93e9b33e2a89ac338b237f300f2);

        // The fixed demo is local, one transaction per held button press.
        btnU = 1;
        wait (led[0] === 1);
        wait (led === 4'b0110);
        repeat (800) begin
            @(negedge clk);
            if (led !== 4'b0110) $fatal(1, "Held demo button retriggered");
            if (tx !== 1) $fatal(1, "Fixed demo unexpectedly transmitted UART data");
        end
        for (page = 0; page < 8; page = page + 1)
            check_page(page);
        btnU = 0;
        repeat (16) @(negedge clk);
        if (received != consumed) $fatal(1, "Unconsumed UART output");
        $display("PASS: tb_board: %0d UART digests, back-to-back echo, two error recoveries, partial reset, held ABC demo, 8 display pages", digest_count);
        $finish;
    end
    initial begin
        #15000000;
        $fatal(1, "tb_board timeout after %0d digests, %0d received and %0d consumed bytes, LEDs %b", digest_count, received, consumed, led);
    end
endmodule
