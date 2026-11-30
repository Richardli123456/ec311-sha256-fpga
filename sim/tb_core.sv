`timescale 1ns/1ps
module tb_core;
    reg clk = 0;
    always #5 clk = ~clk;
    reg reset = 1;

    reg direct_start = 0;
    reg [511:0] direct_block = 0;
    wire [255:0] direct_digest;
    wire direct_done;
    sha256_core dut(
        .clk(clk), .reset(reset), .start(direct_start), .first_block(1'b1),
        .block(direct_block), .digest(direct_digest), .done(direct_done)
    );

    reg start = 0, data_valid = 0;
    reg [15:0] length = 0;
    reg [7:0] data = 0;
    wire data_ready, done;
    wire [255:0] digest;
    sha256_stream stream(
        .clk(clk), .reset(reset), .start(start), .length(length),
        .data(data), .data_valid(data_valid), .data_ready(data_ready),
        .digest(digest), .done(done)
    );

    function automatic [31:0] rotate(input [31:0] x, input integer n);
        rotate = (x >> n) | (x << (32-n));
    endfunction

    task automatic check_padded_abc;
        reg [31:0] words [0:63];
        reg [31:0] x, y;
        integer i;
        begin
            direct_block = {32'h61626380, 448'd0, 32'd24};
            for (i = 0; i < 16; i = i + 1)
                words[i] = direct_block[511-i*32 -: 32];
            for (i = 16; i < 64; i = i + 1) begin
                x = words[i-15];
                y = words[i-2];
                words[i] = words[i-16] + (rotate(x,7) ^ rotate(x,18) ^ (x >> 3))
                         + words[i-7] + (rotate(y,17) ^ rotate(y,19) ^ (y >> 10));
            end
            direct_start = 1;
            @(negedge clk);
            direct_start = 0;
            for (i = 0; i < 64; i = i + 1) begin
                if (dut.schedule_word !== words[i])
                    $fatal(1, "W[%0d]: got %08h expected %08h", i, dut.schedule_word, words[i]);
                repeat (4) @(negedge clk);
            end
            @(negedge clk);
            if (direct_done !== 1 || direct_digest !==
                256'hba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad)
                $fatal(1, "hand-padded abc failed: done=%b digest=%h", direct_done, direct_digest);
            @(negedge clk);
            if (direct_done !== 0)
                $fatal(1, "compression done pulse exceeded one cycle");
        end
    endtask

    task automatic begin_message(input integer count);
        begin
            length = count;
            start = 1;
            @(negedge clk);
            start = 0;
        end
    endtask

    task automatic send_pattern_byte(input integer index);
        begin
            // Hold valid and data steady while the compressor applies backpressure.
            if (index % 17 == 3) begin
                data_valid = 0;
                repeat (2) @(negedge clk);
            end
            data = (index * 37 + 11) & 255;
            data_valid = 1;
            while (!data_ready) @(negedge clk);
            @(negedge clk);
        end
    endtask

    integer vector_count = 0;
    task automatic check_stream(input integer count, input [255:0] expected);
        integer i;
        begin
            begin_message(count);
            for (i = 0; i < count; i = i + 1)
                send_pattern_byte(i);
            data_valid = 0;
            while (!done) @(negedge clk);
            if (digest !== expected)
                $fatal(1, "%0d bytes: got %h expected %h", count, digest, expected);
            @(negedge clk);
            if (done !== 0)
                $fatal(1, "stream done pulse exceeded one cycle");
            vector_count = vector_count + 1;
        end
    endtask

    integer i;
    initial begin
        repeat (3) @(negedge clk);
        reset = 0;
        check_padded_abc();

        // Interrupt one message while receiving and another while compressing.
        begin_message(12);
        send_pattern_byte(0);
        data_valid = 0;
        reset = 1;
        @(negedge clk);
        reset = 0;
        begin_message(100);
        for (i = 0; i < 64; i = i + 1)
            send_pattern_byte(i);
        data_valid = 0;
        repeat (40) @(negedge clk);
        reset = 1;
        @(negedge clk);
        reset = 0;

        // Python hashlib.sha256(bytes((i*37+11)&255 for i in range(n))).
        check_stream(0,     256'he3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855);
        check_stream(1,     256'he7cf46a078fed4fafd0b5e3aff144802b853f8ae459a4f0c14add3314b7cc3a6);
        check_stream(54,    256'h0b35cded48f546833dc4e93133ffc3d7e05c7e41842f4accc39c6e04204c8dde);
        check_stream(55,    256'h2900465fcb533e05a158fd2b3be0e5e3b03740d83060aa3580e0d98a96bf2384);
        check_stream(56,    256'h31454ff48ef36af2f08fd511bdc37d9d5855ac23e992e5ff5445cb6b7674a674);
        check_stream(57,    256'hbcc0a5d3791b985b7550e04ca660a6c63a589ba1edd2283c8e110e5b515df124);
        check_stream(63,    256'h5f6401b96532c36de4e65beec0409b69b1d181864c8009b7a04f43e5d56350d1);
        check_stream(64,    256'h94eb5de4943613fd048dc93393ab06877405faa39c11f53e9386083339833e7e);
        check_stream(65,    256'hfc518669b6eb4b4dd91827ecacef86689c725bd5bab888fd3b26dbb196eec954);
        check_stream(119,   256'hb0dc41b1a384e2f1203f0351b38fbeaafceef577ce1191d5bfc25da39f721eae);
        check_stream(120,   256'h5df24dd802ac26132ce608dcb5f09841eef039ee0f152acf98d26d17fe4e88e6);
        check_stream(127,   256'h0fe729ff19257bd6fec853acc2ea355f6b34b58e6c0f684c3e188fcdfcd9baae);
        check_stream(128,   256'h0aedd4856f8eba0963627336ad5144a9a7dbe12498e6066f0165fc97d8ddee4c);
        check_stream(129,   256'h4f1757ae4bffbae86d775b831765b75af154d52f7deaa46dd378051a2d3ad57f);
        check_stream(255,   256'h3c835ac0bba7147eaa568a76183d465e72ac456df24b55e01d44dc87be05a971);
        check_stream(8193,  256'hd37426b71db09954cacd4d2be0059f5dbd7ad5d32fc42ab0eeda4ed1a4e1bebc);
        check_stream(65535, 256'h11cad04d25d7e2ae2bde1131397c1ee623dcf0731e3e123f278fa192a9d72976);
        $display("PASS tb_core: 64 schedule words, hand-padded abc, two reset interruptions, %0d streaming digests", vector_count);
        $finish;
    end
    initial #10000000 $fatal(1, "tb_core timeout");
endmodule
