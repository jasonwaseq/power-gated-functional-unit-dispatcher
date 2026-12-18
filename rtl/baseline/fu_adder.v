`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : fu_adder  (BASELINE)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// Sequential wrapper around the Lab 1 64-bit Kogge-Stone adder.
//   edge k   : start sampled, a/b/cin captured into input regs
//   edge k+1 : {cout,sum} captured into output regs, done <= 1
//   cycle (k+1,k+2): done = 1, result valid
// Execution latency (start edge -> done sampled): 2 cycles.
////////////////////////////////////////////////////////////////
module fu_adder (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        start,
    input  wire [63:0] a,
    input  wire [63:0] b,
    input  wire        cin,
    output reg         done,
    output reg  [63:0] sum,
    output reg         cout
);

    reg  [63:0] a_r, b_r;
    reg         cin_r;
    reg         busy_q;      // start delayed one cycle

    wire [63:0] sum_w;
    wire        cout_w;

    kogge_stone_64 u_ks (
        .a    (a_r),
        .b    (b_r),
        .cin  (cin_r),
        .sum  (sum_w),
        .cout (cout_w)
    );

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            a_r    <= 64'd0;
            b_r    <= 64'd0;
            cin_r  <= 1'b0;
            busy_q <= 1'b0;
            sum    <= 64'd0;
            cout   <= 1'b0;
            done   <= 1'b0;
        end else begin
            busy_q <= start;
            done   <= busy_q;
            if (start) begin
                a_r   <= a;
                b_r   <= b;
                cin_r <= cin;
            end
            if (busy_q) begin
                sum  <= sum_w;
                cout <= cout_w;
            end
        end
    end

endmodule
