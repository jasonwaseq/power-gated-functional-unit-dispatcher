`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : fu_regfile  (BASELINE)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// 16 x 16-bit register file, one read or write per start.
//   write = 1 : mem[addr] <= wdata at the start edge, rdata <= 0
//   write = 0 : rdata <= mem[addr] at the start edge
//   done is high for the cycle after the start edge.
// Synchronous write, registered output, all registers reset to 0.
// Contents are retained while the FU is in SLEEP/WAKING (no clear
// on sleep). Execution latency: 1 cycle.
////////////////////////////////////////////////////////////////
module fu_regfile (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        start,
    input  wire        write,
    input  wire [3:0]  addr,
    input  wire [15:0] wdata,
    output reg         done,
    output reg  [15:0] rdata
);

    // 16 rows, one register each (not a reg array, so every storage
    // flop appears in the simulation VCD used for power analysis)
    wire [16*16-1:0] rows;
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : g_row
            reg [15:0] q;
            always @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    q <= 16'd0;
                else if (start && write && (addr == i))
                    q <= wdata;
            end
            assign rows[i*16 +: 16] = q;
        end
    endgenerate

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            rdata <= 16'd0;
            done  <= 1'b0;
        end else begin
            done <= start;
            if (start) begin
                if (write) rdata <= 16'd0;
                else       rdata <= rows[addr*16 +: 16];
            end
        end
    end

endmodule
