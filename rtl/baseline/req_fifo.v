`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : req_fifo  (BASELINE)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// Synchronous request FIFO, circular buffer.
//   * DEPTH entries of WIDTH bits (default 3 x 139)
//   * oldest entry always visible on data_out when not empty
//   * pop removes the head on the rising edge (ignored if empty)
//   * push is accepted when not full, or when full and a valid
//     pop happens on the same edge (simultaneous enq/deq)
//   * asynchronous active-low reset clears pointers, count and
//     (baseline only) all storage. Storage is one register per entry
//     (not a reg array) so it is visible in the power VCD.
////////////////////////////////////////////////////////////////
module req_fifo #(
    parameter WIDTH = 139,
    parameter DEPTH = 3
) (
    input  wire             clk,
    input  wire             reset_n,
    input  wire             push,
    input  wire             pop,
    input  wire [WIDTH-1:0] data_in,
    output wire [WIDTH-1:0] data_out,
    output wire             full,
    output wire             empty
);

    function integer clog2;
        input integer v;
        integer t;
        begin
            t = v - 1;
            clog2 = 0;
            while (t > 0) begin
                clog2 = clog2 + 1;
                t = t >> 1;
            end
        end
    endfunction

    localparam PW = (DEPTH > 1) ? clog2(DEPTH) : 1;   // pointer width
    localparam CW = clog2(DEPTH + 1);                 // count width (0..DEPTH)

    reg [PW-1:0]    wr_ptr, rd_ptr;
    reg [CW-1:0]    count;

    wire do_pop  = pop  & ~empty;
    wire do_push = push & (~full | do_pop);

    function [PW-1:0] ptr_inc;
        input [PW-1:0] p;
        begin
            ptr_inc = (p == DEPTH - 1) ? {PW{1'b0}} : p + 1'b1;
        end
    endfunction

    // control
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            wr_ptr <= {PW{1'b0}};
            rd_ptr <= {PW{1'b0}};
            count  <= {CW{1'b0}};
        end else begin
            if (do_push) wr_ptr <= ptr_inc(wr_ptr);
            if (do_pop)  rd_ptr <= ptr_inc(rd_ptr);
            case ({do_push, do_pop})
                2'b10:   count <= count + 1'b1;
                2'b01:   count <= count - 1'b1;
                default: count <= count;
            endcase
        end
    end

    // storage: one register per entry (reset to 0), written on push.
    // Per-entry registers instead of a reg array so every storage flop
    // appears in the simulation VCD used for power analysis.
    wire [DEPTH*WIDTH-1:0] flat;
    genvar g;
    generate
        for (g = 0; g < DEPTH; g = g + 1) begin : g_ent
            reg [WIDTH-1:0] q;
            always @(posedge clk or negedge reset_n) begin
                if (!reset_n)
                    q <= {WIDTH{1'b0}};
                else if (do_push && (wr_ptr == g))
                    q <= data_in;
            end
            assign flat[g*WIDTH +: WIDTH] = q;
        end
    endgenerate

    assign data_out = flat[rd_ptr*WIDTH +: WIDTH];
    assign full     = (count == DEPTH);
    assign empty    = (count == {CW{1'b0}});

endmodule
