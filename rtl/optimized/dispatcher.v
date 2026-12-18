`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : dispatcher  (OPTIMIZED)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// Compressed payload (131 b) = {wide X[128:21], narrow {unit, X[20:0]}}
//   ADD : X = {cin, b[63:0], a[63:0]}
//   ALU : X[7:0] = a[7:0], X[15:8] = b[7:0], X[18:16] = opcode
//   REG : X[15:0] = wdata (= req_a[15:0]), X[19:16] = addr, X[20] = write
//
// Service sequence for one request (n = pop / wake-start edge):
//   edge n      : head popped into the hold register, wake_req sent
//   edge n+1..10: FU WAKING (10 complete cycles)
//   edge n+10   : fu_start sampled by the FU (start is driven during
//                 the last waking cycle from fu_wake_done), FU becomes
//                 ACTIVE and captures its result
//   cycle n+10..n+11 : done = 1 -> resp_valid = 1 (one cycle)
//   edge n+11   : sleep_req sampled (FU -> SLEEP); the next request
//                 may be popped on this same edge if it targets a
//                 DIFFERENT FU (no overlap: the previous response
//                 is captured by the requester on this edge). A
//                 request for the SAME FU waits one cycle so that FU
//                 is seen in SLEEP before its new wake-up.
//
// Changes versus the baseline dispatcher:
//  * no FSM state register beyond 'busy' (wake count lives in the
//    power controller)
//  * hold register is 131 b, split into narrow/wide fields; the
//    wide field is only loaded for ADD requests (clock-gated), no reset
//  * no response registers: resp_valid is the OR of the FU done
//    pulses (each is a registered one-cycle pulse) and resp_data is
//    an AND-OR mux of the FU result registers gated by done, so the
//    response bus only toggles when a response is presented
////////////////////////////////////////////////////////////////
module dispatcher #(
    parameter NW = 23,
    parameter WW = 108
) (
    input  wire          clk,
    input  wire          reset_n,

    // FIFO side
    input  wire          fifo_empty,
    input  wire [NW+WW-1:0] fifo_head,
    output wire          fifo_pop,

    // power controller side
    output wire [2:0]    wake_req,
    output wire [2:0]    sleep_req,
    input  wire [2:0]    fu_wake_done,

    // functional-unit side
    output wire [2:0]    fu_start,
    output wire [63:0]   add_a,
    output wire [63:0]   add_b,
    output wire          add_cin,
    output wire [7:0]    alu_a,
    output wire [7:0]    alu_b,
    output wire [2:0]    alu_opcode,
    output wire          rf_write,
    output wire [3:0]    rf_addr,
    output wire [15:0]   rf_wdata,
    input  wire [2:0]    fu_done,
    input  wire [64:0]   add_result,
    input  wire [15:0]   alu_result,
    input  wire [15:0]   rf_rdata,

    // external response
    output wire          resp_valid,
    output wire [64:0]   resp_data,
    output wire [1:0]    resp_unit
);

    function [2:0] unit_onehot;
        input [1:0] u;
        begin
            case (u)
                2'b00:   unit_onehot = 3'b001;   // ALU
                2'b01:   unit_onehot = 3'b010;   // ADD
                default: unit_onehot = 3'b100;   // REG (11 reserved)
            endcase
        end
    endfunction

    reg          busy;
    reg [NW-1:0] cur_n;     // {unit, X[20:0]}
    reg [WW-1:0] cur_w;     // X[128:21]

    wire [2:0] head_sel = unit_onehot(fifo_head[NW-1:NW-2]);
    wire [2:0] cur_sel  = unit_onehot(cur_n[NW-1:NW-2]);
    wire       resp_now = |fu_done;

    // pop when idle, or on the response cycle if the next request
    // targets a different FU
    assign fifo_pop  = ~fifo_empty &
                       (~busy | (resp_now & ~|(head_sel & cur_sel)));
    assign wake_req  = {3{fifo_pop}} & head_sel;
    assign fu_start  = {3{busy}} & fu_wake_done;
    assign sleep_req = fu_done;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            busy <= 1'b0;
        else if (fifo_pop)
            busy <= 1'b1;
        else if (resp_now)
            busy <= 1'b0;
    end

    always @(posedge clk)
        if (fifo_pop)
            cur_n <= fifo_head[NW-1:0];

    always @(posedge clk)
        if (fifo_pop & head_sel[1])
            cur_w <= fifo_head[NW+WW-1:NW];

    // operand routing
    wire [128:0] X = {cur_w, cur_n[20:0]};
    assign add_a      = X[63:0];
    assign add_b      = X[127:64];
    assign add_cin    = X[128];
    assign alu_a      = X[7:0];
    assign alu_b      = X[15:8];
    assign alu_opcode = X[18:16];
    assign rf_wdata   = X[15:0];
    assign rf_addr    = X[19:16];
    assign rf_write   = X[20];

    // response (done-gated AND-OR select)
    wire rf_rd = fu_done[2] & ~rf_write;

    assign resp_valid       = resp_now;
    assign resp_unit        = cur_n[NW-1:NW-2];
    assign resp_data[64:16] = add_result[64:16] & {49{fu_done[1]}};
    assign resp_data[15:0]  = (add_result[15:0] & {16{fu_done[1]}})
                            | (alu_result       & {16{fu_done[0]}})
                            | (rf_rdata         & {16{rf_rd}});

endmodule
