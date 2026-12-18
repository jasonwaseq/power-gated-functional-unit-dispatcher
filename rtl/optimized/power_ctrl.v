`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : power_ctrl  (OPTIMIZED)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// Same SLEEP / WAKING / ACTIVE behavior per FU as the baseline:
//   wake_req[i] sampled at edge n -> fu_waking[i] = 1 from edge n
//   to edge n+WAKE_CYCLES, fu_active[i] = 1 from edge n+WAKE_CYCLES
//   until sleep_req[i] is sampled.
//
// Area/power changes:
//  * Each FU's state is two flops (waking, active); the per-FU
//    4-bit counters of the baseline are replaced by ONE shared
//    counter. This is safe because the dispatcher keeps at most
//    one request (one FU) in service, so at most one FU is ever
//    waking. (The testbench checks this mutual exclusion.)
//  * The counter only loads while some FU is waking, so it is
//    clock-gated the rest of the time.
//  * fu_wake_done[i] = 1 during the last (10th) WAKING cycle. The
//    dispatcher uses it to issue start so the FU samples start at
//    edge n+10 exactly, the earliest edge the spec allows.
////////////////////////////////////////////////////////////////
module power_ctrl #(
    parameter NUM_FU      = 3,
    parameter WAKE_CYCLES = 10
) (
    input  wire              clk,
    input  wire              reset_n,
    input  wire [NUM_FU-1:0] wake_req,
    input  wire [NUM_FU-1:0] sleep_req,
    output wire [NUM_FU-1:0] fu_active,
    output wire [NUM_FU-1:0] fu_waking,
    output wire [NUM_FU-1:0] fu_wake_done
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

    localparam CNTW = clog2(WAKE_CYCLES);

    reg [NUM_FU-1:0] waking_q, active_q;
    reg [CNTW-1:0]   cnt;

    wire any_waking = |waking_q;
    wire wake_last  = any_waking & (cnt == WAKE_CYCLES - 1);

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            waking_q <= {NUM_FU{1'b0}};
            active_q <= {NUM_FU{1'b0}};
        end else begin
            waking_q <= (waking_q & ~{NUM_FU{wake_last}}) | wake_req;
            active_q <= (active_q & ~sleep_req) | (waking_q & {NUM_FU{wake_last}});
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            cnt <= {CNTW{1'b0}};
        else if (|wake_req)
            cnt <= {CNTW{1'b0}};
        else if (any_waking)
            cnt <= wake_last ? {CNTW{1'b0}} : cnt + 1'b1;
    end

    assign fu_waking    = waking_q;
    assign fu_active    = active_q;
    assign fu_wake_done = waking_q & {NUM_FU{wake_last}};

endmodule
