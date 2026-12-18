`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : fu_alu  (BASELINE)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// Wrapper that adds the start/done protocol to the unchanged
// Lab 2 ALU (registered inputs, registered 16-bit output, exact
// Lab 2 opcode encoding). The dispatcher holds a/b/opcode stable
// for the whole service interval, so the Lab 2 input registers
// hold the request operands at the start edge.
//   edge k   : start sampled, Lab 2 input regs hold a/b/opcode
//   edge k+1 : Lab 2 output reg holds the result, done <= 1
// Execution latency (start edge -> done sampled): 2 cycles.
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

    reg busy_q;

    Lab2_ALU u_lab2_alu (
        .clk_p_i   (clk),
        .reset_n_i (reset_n),
        .data_a_i  (a),
        .data_b_i  (b),
        .inst_i    (opcode),
        .data_o    (result)
    );

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            busy_q <= 1'b0;
            done   <= 1'b0;
        end else begin
            busy_q <= start;
            done   <= busy_q;
        end
    end

endmodule
