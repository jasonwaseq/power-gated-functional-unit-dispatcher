`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : fu_regfile  (OPTIMIZED)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// 16 x 16-bit register file, same behavior as the baseline:
// synchronous write, registered read data, all registers reset to
// zero, contents retained in SLEEP/WAKING.
//
// Optimizations:
//  * Each 16-bit row has its own write enable (start & write &
//    addr == i), so each row maps onto one integrated clock gate
//    and only the written row is clocked.
//  * The read register loads only on reads and has no reset (the
//    response is qualified by done). For writes the dispatcher
//    returns 0, so the read register is not clocked on writes.
// Execution latency: 1 cycle.
////////////////////////////////////////////////////////////////
module fu_regfile (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        start,
    input  wire        write,
    input  wire [3:0]  addr,
    input  wire [15:0] wdata,
    output reg         done,
    output wire [15:0] rdata
);

    wire [16*16-1:0] rows;

    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : g_row
            reg [15:0] q;
            always @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    q <= 16'd0;
                else if (start & write & (addr == i))
                    q <= wdata;
            end
            assign rows[i*16 +: 16] = q;
        end
    endgenerate

    reg [15:0] rdata_q;
    always @(posedge clk)
        if (start & ~write)
            rdata_q <= rows[addr*16 +: 16];

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) done <= 1'b0;
        else          done <= start;
    end

    assign rdata = rdata_q;

endmodule
