`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
//
// Module: Lab2_ALU.v      (reused unchanged from Lab 2)
// Author: Jason Waseq
//
// Description:
//      8-bit ALU with registered inputs and a registered 16-bit
//      output. Operands A and B are unsigned; the output is a
//      16-bit two's-complement value.
//
//      Pipeline: edge n   : data_a_i, data_b_i, inst_i -> input regs
//                comb     : ALU computes from the input regs
//                edge n+1 : ALU result -> output reg (data_o)
//
//      inst_i | Operation
//      -------+-------------------------------------------
//       000   | A + B           (unsigned, zero-extended)
//       001   | A - B           (16-bit two's complement)
//       010   | A * B           (unsigned, 16-bit product)
//       011   | A & B           (zero-extended)
//       100   | A ^ B           (zero-extended)
//       101   | unused -> 0
//       110   | 4 * (A - B)     (16-bit two's complement)
//       111   | unused -> 0
//
////////////////////////////////////////////////////////////////
module Lab2_ALU (
    clk_p_i,
    reset_n_i,
    data_a_i,
    data_b_i,
    inst_i,
    data_o
);

input           clk_p_i;
input           reset_n_i;
input   [7:0]   data_a_i;
input   [7:0]   data_b_i;
input   [2:0]   inst_i;

output  [15:0]  data_o;

wire    [15:0]  out_inst_0;      // A + B
wire    [15:0]  out_inst_1;      // A - B
wire    [15:0]  out_inst_2;      // A * B
wire    [15:0]  out_inst_3;      // A & B
wire    [15:0]  out_inst_4;      // A ^ B
wire    [15:0]  out_inst_6;      // 4*(A-B)

reg     [15:0]  ALU_out_inst;
wire    [15:0]  ALU_d2_w;
reg     [15:0]  ALU_d2_r;

reg     [7:0]   Data_A_o_r;
reg     [7:0]   Data_B_o_r;
reg     [2:0]   Inst_o_r;

assign out_inst_0 = {8'b0, Data_A_o_r} + {8'b0, Data_B_o_r};
assign out_inst_1 = {8'b0, Data_A_o_r} - {8'b0, Data_B_o_r};
assign out_inst_2 = {8'b0, Data_A_o_r} * {8'b0, Data_B_o_r};
assign out_inst_3 = {8'b0, (Data_A_o_r & Data_B_o_r)};
assign out_inst_4 = {8'b0, (Data_A_o_r ^ Data_B_o_r)};
assign out_inst_6 = {out_inst_1[13:0], 2'b00};

assign ALU_d2_w = ALU_out_inst;
assign data_o   = ALU_d2_r;

always @(*) begin
    case (Inst_o_r)
        3'b000:  ALU_out_inst = out_inst_0;
        3'b001:  ALU_out_inst = out_inst_1;
        3'b010:  ALU_out_inst = out_inst_2;
        3'b011:  ALU_out_inst = out_inst_3;
        3'b100:  ALU_out_inst = out_inst_4;
        3'b101:  ALU_out_inst = 16'b0;
        3'b110:  ALU_out_inst = out_inst_6;
        3'b111:  ALU_out_inst = 16'b0;
        default: ALU_out_inst = 16'b0;
    endcase
end

always @(posedge clk_p_i or negedge reset_n_i) begin
    if (reset_n_i == 1'b0) begin
        ALU_d2_r   <= {(16){1'b0}};
        Data_A_o_r <= {(8){1'b0}};
        Data_B_o_r <= {(8){1'b0}};
        Inst_o_r   <= 3'b111;
    end
    else begin
        ALU_d2_r   <= ALU_d2_w;
        Data_A_o_r <= data_a_i;
        Data_B_o_r <= data_b_i;
        Inst_o_r   <= inst_i;
    end
end

endmodule
