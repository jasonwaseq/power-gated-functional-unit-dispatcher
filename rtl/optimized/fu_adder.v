`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : fu_adder  (OPTIMIZED)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// 64-bit adder FU.
//  * Behavioral a + b + cin: Genus picks the smallest adder
//    architecture that meets the clock (the 600 ps cycle does not
//    need the area-hungry Kogge-Stone tree from Lab 1).
//  * No input registers: the dispatcher holds the operands stable
//    from the pop edge through the response, so the result is
//    captured directly at the start edge.
//  * Result register loads only on start (clock-gated) and has no
//    reset; done is reset so reset clears completion.
//   edge k : start sampled -> {cout,sum} captured, done <= 1
// Execution latency (start edge -> done sampled): 1 cycle.
////////////////////////////////////////////////////////////////
module fu_adder (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        start,
    input  wire [63:0] a,
    input  wire [63:0] b,
    input  wire        cin,
    output reg         done,
    output wire [63:0] sum,
    output wire        cout
);

    wire [64:0] sum_w = {1'b0, a} + {1'b0, b} + {64'd0, cin};
    reg  [64:0] res_q;

    always @(posedge clk)
        if (start)
            res_q <= sum_w;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) done <= 1'b0;
        else          done <= start;
    end

    assign {cout, sum} = res_q;

endmodule
