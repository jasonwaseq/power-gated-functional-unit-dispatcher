`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : fu_alu  (OPTIMIZED)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// 8-bit ALU, identical function and opcode encoding to Lab 2:
//   000 A+B   001 A-B   010 A*B   011 A&B   100 A^B
//   101 0     110 4*(A-B)          111 0     (unused codes -> 0)
// 16-bit result: unsigned for +,*,&,^; two's complement for -, 4(A-B).
//
// Optimizations versus the Lab 2 ALU:
//  * No input registers (operands held stable by the dispatcher).
//  * One shared 9-bit adder/subtractor for 000, 001 and 110:
//      sub = 0 : {0,A} + {0,B}        = A+B      (zero-extend)
//      sub = 1 : {0,A} + {1,~B} + 1   = A-B mod 512 (sign-extend)
//    4*(A-B) is the difference shifted left by two (wiring only).
//  * Result register loads only on start (clock-gated), no reset.
//   edge k : start sampled -> result captured, done <= 1
// Execution latency (start edge -> done sampled): 1 cycle.
////////////////////////////////////////////////////////////////
module fu_alu (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        start,
    input  wire [7:0]  a,
    input  wire [7:0]  b,
    input  wire [2:0]  opcode,
    output reg         done,
    output wire [15:0] result
);

    wire        sub   = (opcode == 3'b001) | (opcode == 3'b110);
    wire [8:0]  as9   = {1'b0, a} + {sub, b ^ {8{sub}}} + {8'd0, sub};
    wire [15:0] add16 = {7'd0, as9};               // 0..510
    wire [15:0] dif16 = {{7{as9[8]}}, as9};        // -255..255
    wire [15:0] mul16 = a * b;                     // 0..65025

    reg  [15:0] alu_w;
    always @(*) begin
        case (opcode)
            3'b000:  alu_w = add16;
            3'b001:  alu_w = dif16;
            3'b010:  alu_w = mul16;
            3'b011:  alu_w = {8'd0, a & b};
            3'b100:  alu_w = {8'd0, a ^ b};
            3'b110:  alu_w = {dif16[13:0], 2'b00};
            default: alu_w = 16'd0;                // 101, 111 (unused)
        endcase
    end

    reg [15:0] res_q;
    always @(posedge clk)
        if (start)
            res_q <= alu_w;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) done <= 1'b0;
        else          done <= start;
    end

    assign result = res_q;

endmodule
