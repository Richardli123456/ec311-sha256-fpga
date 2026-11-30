`timescale 1ns/1ps
// Sixteen consecutive schedule words. The oldest entry is W[t].
module sha256_schedule(
    input  wire         clk,
    input  wire         load,
    input  wire         prepare,
    input  wire         advance,
    input  wire [511:0] block,
    output wire [31:0]  word
);
    reg [31:0] window [0:15];
    reg [31:0] low_pair, high_pair;
    integer i;

    function [31:0] sigma0;
        input [31:0] x;
        begin
            sigma0 = {x[6:0], x[31:7]} ^ {x[17:0], x[31:18]} ^ (x >> 3);
        end
    endfunction

    function [31:0] sigma1;
        input [31:0] x;
        begin
            sigma1 = {x[16:0], x[31:17]} ^ {x[18:0], x[31:19]} ^ (x >> 10);
        end
    endfunction

    assign word = window[0];
    always @(posedge clk) begin
        if (prepare) begin
            low_pair  <= window[0] + sigma0(window[1]);
            high_pair <= window[9] + sigma1(window[14]);
        end
        if (load) begin
            for (i = 0; i < 16; i = i + 1)
                window[i] <= block[511-i*32 -: 32];
        end else if (advance) begin
            for (i = 0; i < 15; i = i + 1)
                window[i] <= window[i+1];
            window[15] <= low_pair + high_pair;
        end
    end
endmodule
