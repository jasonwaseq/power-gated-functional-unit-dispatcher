`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : req_fifo  (OPTIMIZED)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// Same FIFO behavior as the baseline (depth 3, head visible when
// not empty, push allowed when not full or when popping on the
// same edge, reset empties the FIFO). Differences:
//
//  1. Compressed payload. Each entry stores only the fields the
//     target unit needs (131 b instead of 139 b), split into
//       narrow field (NARROW_W = 23 b) : {unit, X[20:0]}
//       wide field   (WIDE_W   = 108 b): X[128:21]  (adder only)
//  2. Field-gated writes. The narrow field is written on every
//     push; the wide field only when wide_we = 1 (ADD request).
//     Each field of each entry has its own load enable, so Genus
//     maps every group onto one integrated clock gate.
//  3. Storage has no reset. Reset clears the pointers and count,
//     which makes every entry invalid; stale data is never read.
////////////////////////////////////////////////////////////////
module req_fifo #(
    parameter NARROW_W = 23,
    parameter WIDE_W   = 108,
    parameter DEPTH    = 3
) (
    input  wire                       clk,
    input  wire                       reset_n,
    input  wire                       push,
    input  wire                       pop,
    input  wire                       wide_we,   // store the wide field
    input  wire [NARROW_W+WIDE_W-1:0] data_in,   // {wide, narrow}
    output wire [NARROW_W+WIDE_W-1:0] data_out,
    output wire                       full,
    output wire                       empty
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

    localparam W  = NARROW_W + WIDE_W;
    localparam PW = (DEPTH > 1) ? clog2(DEPTH) : 1;
    localparam CW = clog2(DEPTH + 1);

    reg [PW-1:0] wr_ptr, rd_ptr;
    reg [CW-1:0] count;

    wire do_pop  = pop  & ~empty;
    wire do_push = push & (~full | do_pop);

    function [PW-1:0] ptr_inc;
        input [PW-1:0] p;
        begin
            ptr_inc = (p == DEPTH - 1) ? {PW{1'b0}} : p + 1'b1;
        end
    endfunction

    // ---------------- control (reset) ----------------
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

    // ---------------- storage (no reset, gated loads) ----------------
    wire [DEPTH*W-1:0] flat;

    genvar g;
    generate
        for (g = 0; g < DEPTH; g = g + 1) begin : g_ent
            reg  [NARROW_W-1:0] n_q;
            reg  [WIDE_W-1:0]   w_q;
            wire we = do_push & (wr_ptr == g);

            always @(posedge clk)
                if (we)
                    n_q <= data_in[NARROW_W-1:0];

            always @(posedge clk)
                if (we & wide_we)
                    w_q <= data_in[W-1:NARROW_W];

            assign flat[g*W +: W] = {w_q, n_q};
        end
    endgenerate

    assign data_out = flat[rd_ptr*W +: W];
    assign full     = (count == DEPTH);
    assign empty    = (count == {CW{1'b0}});

endmodule
