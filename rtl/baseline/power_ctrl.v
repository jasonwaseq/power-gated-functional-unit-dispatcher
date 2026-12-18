`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : power_ctrl  (BASELINE)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// Logical power-state controller, one independent FSM per FU.
//   bit 0 = ALU, bit 1 = ADD, bit 2 = REG
//
//   SLEEP  --wake_req-->  WAKING  --(WAKE_CYCLES edges)-->  ACTIVE
//   ACTIVE --sleep_req--> SLEEP
//
// Timing: if wake_req is sampled at edge n, fu_waking is high from
// edge n to edge n+WAKE_CYCLES (exactly WAKE_CYCLES clock cycles) and
// fu_active becomes 1 at edge n+WAKE_CYCLES.
// Both status bits are 0 in SLEEP. All FUs reset to SLEEP.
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
    output wire [NUM_FU-1:0] fu_waking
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

    localparam [1:0] S_SLEEP  = 2'd0,
                     S_WAKING = 2'd1,
                     S_ACTIVE = 2'd2;

    genvar i;
    generate
        for (i = 0; i < NUM_FU; i = i + 1) begin : g_fu
            reg [1:0]      st;
            reg [CNTW-1:0] cnt;

            always @(posedge clk or negedge reset_n) begin
                if (!reset_n) begin
                    st  <= S_SLEEP;
                    cnt <= {CNTW{1'b0}};
                end else begin
                    case (st)
                        S_SLEEP: begin
                            if (wake_req[i]) begin
                                st  <= S_WAKING;
                                cnt <= {CNTW{1'b0}};
                            end
                        end
                        S_WAKING: begin
                            if (cnt == WAKE_CYCLES - 1) begin
                                st  <= S_ACTIVE;
                                cnt <= {CNTW{1'b0}};
                            end else begin
                                cnt <= cnt + 1'b1;
                            end
                        end
                        S_ACTIVE: begin
                            if (sleep_req[i])
                                st <= S_SLEEP;
                        end
                        default: st <= S_SLEEP;
                    endcase
                end
            end

            assign fu_waking[i] = (st == S_WAKING);
            assign fu_active[i] = (st == S_ACTIVE);
        end
    endgenerate

endmodule
