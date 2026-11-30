`timescale 1ns/1ps
// Nexys A7 active-low common-anode display. AN0 is the rightmost digit.
// At 100 MHz, SCAN_BITS=17 refreshes each digit about 763 times per second.
module digest_display #(parameter integer SCAN_BITS = 17) (
    input  wire        clk,
    input  wire [31:0] word,
    output reg   [6:0] seg = 7'h7f,
    output reg   [7:0] an = 8'hff
);
    reg [SCAN_BITS-1:0] scan_count = 0;
    wire [2:0] digit = scan_count[SCAN_BITS-1 -: 3];
    wire [3:0] nibble = word[{digit, 2'b00} +: 4];

    always @(posedge clk) begin
        scan_count <= scan_count + 1'b1;
        an <= ~(8'b0000_0001 << digit);
        // seg[6:0] = {g, f, e, d, c, b, a}.
        case (nibble)
            4'h0: seg <= 7'h40;
            4'h1: seg <= 7'h79;
            4'h2: seg <= 7'h24;
            4'h3: seg <= 7'h30;
            4'h4: seg <= 7'h19;
            4'h5: seg <= 7'h12;
            4'h6: seg <= 7'h02;
            4'h7: seg <= 7'h78;
            4'h8: seg <= 7'h00;
            4'h9: seg <= 7'h10;
            4'ha: seg <= 7'h08;
            4'hb: seg <= 7'h03;
            4'hc: seg <= 7'h46;
            4'hd: seg <= 7'h21;
            4'he: seg <= 7'h06;
            4'hf: seg <= 7'h0e;
            default: seg <= 7'h7f;
        endcase
    end
endmodule
