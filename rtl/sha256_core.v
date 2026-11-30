`timescale 1ns/1ps
// Compress one big-endian block. Pulse start while idle. Set first_block for
// the first block of each message. On done, digest holds the chaining value.
module sha256_core(
    input  wire         clk,
    input  wire         reset,
    input  wire         start,
    input  wire         first_block,
    input  wire [511:0] block,
    output reg  [255:0] digest,
    output reg          done
);
    localparam [255:0] IV =
        256'h6a09e667bb67ae853c6ef372a54ff53a510e527f9b05688c1f83d9ab5be0cd19;
    localparam [2:0] IDLE=0, TERMS=1, PAIRS=2, SUM=3, UPDATE=4, FINISH=5;

    reg [2:0] state;
    reg [5:0] round_index;
    reg [255:0] base_state;
    wire [255:0] initial_state = first_block ? IV : digest;
    reg [31:0] a, b, c, d, e, f, g, h;

    wire [31:0] schedule_word;
    sha256_schedule schedule(
        .clk(clk), .load(state == IDLE && start && !reset),
        .prepare(state == TERMS), .advance(state == UPDATE),
        .block(block), .word(schedule_word)
    );

    function [31:0] round_constant;
        input [5:0] index;
        begin
            case (index)
                6'd0: round_constant = 32'h428a2f98;
                6'd1: round_constant = 32'h71374491;
                6'd2: round_constant = 32'hb5c0fbcf;
                6'd3: round_constant = 32'he9b5dba5;
                6'd4: round_constant = 32'h3956c25b;
                6'd5: round_constant = 32'h59f111f1;
                6'd6: round_constant = 32'h923f82a4;
                6'd7: round_constant = 32'hab1c5ed5;
                6'd8: round_constant = 32'hd807aa98;
                6'd9: round_constant = 32'h12835b01;
                6'd10: round_constant = 32'h243185be;
                6'd11: round_constant = 32'h550c7dc3;
                6'd12: round_constant = 32'h72be5d74;
                6'd13: round_constant = 32'h80deb1fe;
                6'd14: round_constant = 32'h9bdc06a7;
                6'd15: round_constant = 32'hc19bf174;
                6'd16: round_constant = 32'he49b69c1;
                6'd17: round_constant = 32'hefbe4786;
                6'd18: round_constant = 32'h0fc19dc6;
                6'd19: round_constant = 32'h240ca1cc;
                6'd20: round_constant = 32'h2de92c6f;
                6'd21: round_constant = 32'h4a7484aa;
                6'd22: round_constant = 32'h5cb0a9dc;
                6'd23: round_constant = 32'h76f988da;
                6'd24: round_constant = 32'h983e5152;
                6'd25: round_constant = 32'ha831c66d;
                6'd26: round_constant = 32'hb00327c8;
                6'd27: round_constant = 32'hbf597fc7;
                6'd28: round_constant = 32'hc6e00bf3;
                6'd29: round_constant = 32'hd5a79147;
                6'd30: round_constant = 32'h06ca6351;
                6'd31: round_constant = 32'h14292967;
                6'd32: round_constant = 32'h27b70a85;
                6'd33: round_constant = 32'h2e1b2138;
                6'd34: round_constant = 32'h4d2c6dfc;
                6'd35: round_constant = 32'h53380d13;
                6'd36: round_constant = 32'h650a7354;
                6'd37: round_constant = 32'h766a0abb;
                6'd38: round_constant = 32'h81c2c92e;
                6'd39: round_constant = 32'h92722c85;
                6'd40: round_constant = 32'ha2bfe8a1;
                6'd41: round_constant = 32'ha81a664b;
                6'd42: round_constant = 32'hc24b8b70;
                6'd43: round_constant = 32'hc76c51a3;
                6'd44: round_constant = 32'hd192e819;
                6'd45: round_constant = 32'hd6990624;
                6'd46: round_constant = 32'hf40e3585;
                6'd47: round_constant = 32'h106aa070;
                6'd48: round_constant = 32'h19a4c116;
                6'd49: round_constant = 32'h1e376c08;
                6'd50: round_constant = 32'h2748774c;
                6'd51: round_constant = 32'h34b0bcb5;
                6'd52: round_constant = 32'h391c0cb3;
                6'd53: round_constant = 32'h4ed8aa4a;
                6'd54: round_constant = 32'h5b9cca4f;
                6'd55: round_constant = 32'h682e6ff3;
                6'd56: round_constant = 32'h748f82ee;
                6'd57: round_constant = 32'h78a5636f;
                6'd58: round_constant = 32'h84c87814;
                6'd59: round_constant = 32'h8cc70208;
                6'd60: round_constant = 32'h90befffa;
                6'd61: round_constant = 32'ha4506ceb;
                6'd62: round_constant = 32'hbef9a3f7;
                6'd63: round_constant = 32'hc67178f2;
                default: round_constant = 32'd0;
            endcase
        end
    endfunction

    wire [31:0] sum0 = {a[1:0], a[31:2]} ^ {a[12:0], a[31:13]} ^ {a[21:0], a[31:22]};
    wire [31:0] sum1 = {e[5:0], e[31:6]} ^ {e[10:0], e[31:11]} ^ {e[24:0], e[31:25]};
    wire [31:0] choose = (e & f) ^ (~e & g);
    wire [31:0] majority = (a & b) ^ (a & c) ^ (b & c);

    reg [31:0] h_plus_k, current_word, sum1_term, choose_term;
    reg [31:0] sum0_term, majority_term, hkw, sum1_choose, t1, t2;
    always @(posedge clk) begin
        if (reset) begin
            state  <= IDLE;
            digest <= 256'd0;
            done   <= 1'b0;
        end else begin
            done <= 1'b0;
            case (state)
                IDLE: if (start) begin
                    base_state <= initial_state;
                    {a,b,c,d,e,f,g,h} <= initial_state;
                    round_index <= 0;
                    state <= TERMS;
                end
                TERMS: begin
                    h_plus_k <= h + round_constant(round_index);
                    current_word <= schedule_word;
                    sum1_term <= sum1;
                    choose_term <= choose;
                    sum0_term <= sum0;
                    majority_term <= majority;
                    state <= PAIRS;
                end
                PAIRS: begin
                    hkw <= h_plus_k + current_word;
                    sum1_choose <= sum1_term + choose_term;
                    t2 <= sum0_term + majority_term;
                    state <= SUM;
                end
                SUM: begin
                    t1 <= hkw + sum1_choose;
                    state <= UPDATE;
                end
                UPDATE: begin
                    a <= t1 + t2;
                    b <= a;
                    c <= b;
                    d <= c;
                    e <= d + t1;
                    f <= e;
                    g <= f;
                    h <= g;
                    round_index <= round_index + 1'b1;
                    state <= round_index == 63 ? FINISH : TERMS;
                end
                FINISH: begin
                    digest <= {base_state[255:224] + a, base_state[223:192] + b,
                               base_state[191:160] + c, base_state[159:128] + d,
                               base_state[127:96] + e,  base_state[95:64] + f,
                               base_state[63:32] + g,   base_state[31:0] + h};
                    done <= 1'b1;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
