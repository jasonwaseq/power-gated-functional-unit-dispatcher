`timescale 1ps/1ps

module kogge_stone_64 (
    input  wire [63:0] a,
    input  wire [63:0] b,
    input  wire        cin,
    output wire [63:0] sum,
    output wire        cout
);

    // Bit propagate and generate
    wire [63:0] p, g;

    assign p = a ^ b;
    assign g = a & b;

    // Six prefix stages: distances 1, 2, 4, 8, 16, 32
    wire [63:0] P [0:6];
    wire [63:0] G [0:6];

    assign P[0] = p;
    assign G[0] = g;

    genvar s, i;

    generate
        for (s = 0; s < 6; s = s + 1) begin : PREFIX_STAGE
            for (i = 0; i < 64; i = i + 1) begin : PREFIX_BIT

                if (i >= (1 << s)) begin : COMBINE

                    // Group generate
                    assign G[s+1][i] =
                        G[s][i] |
                        (P[s][i] & G[s][i-(1<<s)]);

                    // Group propagate
                    assign P[s+1][i] =
                        P[s][i] &
                        P[s][i-(1<<s)];

                end else begin : PASS

                    assign G[s+1][i] = G[s][i];
                    assign P[s+1][i] = P[s][i];

                end
            end
        end
    endgenerate

    // Carry generation
    wire [64:0] c;

    assign c[0] = cin;

    generate
        for (i = 0; i < 64; i = i + 1) begin : CARRY_GEN
            assign c[i+1] =
                G[6][i] | (P[6][i] & cin);
        end
    endgenerate

    // Final sum
    assign sum  = p ^ c[63:0];
    assign cout = c[64];

endmodule
