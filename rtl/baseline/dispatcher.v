`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : dispatcher  (BASELINE)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// Request dispatcher. FSM: IDLE -> WAKE -> EXEC -> RESP -> IDLE
//
//   IDLE : if the FIFO is not empty, pop the head into the
//          current-request register and send wake_req to the
//          target FU (same edge = wake-up start edge n).
//   WAKE : wait for the registered fu_active of the target FU
//          (set at edge n+10), then pulse fu_start (sampled n+11).
//   EXEC : wait for fu_done; on that edge capture the result into
//          the response registers and send sleep_req.
//   RESP : resp_valid = 1 for exactly one cycle.
//
// Payload layout (139 b): {unit[1:0], opcode[2:0], a[63:0],
//                          b[63:0], addr[3:0], cin, write}
// Unit encoding: ALU=00, ADD=01, REG=10. FU vector bits:
//   bit0 = ALU, bit1 = ADD, bit2 = REG
////////////////////////////////////////////////////////////////
module dispatcher (
    input  wire         clk,
    input  wire         reset_n,

    // FIFO side
    input  wire         fifo_empty,
    input  wire [138:0] fifo_head,
    output reg          fifo_pop,

    // power controller side
    output reg  [2:0]   wake_req,
    output reg  [2:0]   sleep_req,
    input  wire [2:0]   fu_active,

    // functional-unit side
    output reg  [2:0]   fu_start,
    output wire [63:0]  add_a,
    output wire [63:0]  add_b,
    output wire         add_cin,
    output wire [7:0]   alu_a,
    output wire [7:0]   alu_b,
    output wire [2:0]   alu_opcode,
    output wire         rf_write,
    output wire [3:0]   rf_addr,
    output wire [15:0]  rf_wdata,
    input  wire [2:0]   fu_done,
    input  wire [64:0]  add_result,
    input  wire [15:0]  alu_result,
    input  wire [15:0]  rf_rdata,

    // external response
    output reg          resp_valid,
    output reg  [64:0]  resp_data,
    output reg  [1:0]   resp_unit
);

    localparam [1:0] S_IDLE = 2'd0,
                     S_WAKE = 2'd1,
                     S_EXEC = 2'd2,
                     S_RESP = 2'd3;

    reg [1:0]   state, nstate;
    reg [138:0] cur;               // request in service

    // payload fields of the current request
    wire [1:0]  cur_unit   = cur[138:137];
    wire [2:0]  cur_opcode = cur[136:134];
    wire [63:0] cur_a      = cur[133:70];
    wire [63:0] cur_b      = cur[69:6];
    wire [3:0]  cur_addr   = cur[5:2];
    wire        cur_cin    = cur[1];
    wire        cur_write  = cur[0];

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

    wire [2:0] head_sel = unit_onehot(fifo_head[138:137]);
    wire [2:0] cur_sel  = unit_onehot(cur_unit);
    wire       cur_done = |(fu_done & cur_sel);

    // operand routing (held stable for the whole service interval)
    assign add_a      = cur_a;
    assign add_b      = cur_b;
    assign add_cin    = cur_cin;
    assign alu_a      = cur_a[7:0];
    assign alu_b      = cur_b[7:0];
    assign alu_opcode = cur_opcode;
    assign rf_write   = cur_write;
    assign rf_addr    = cur_addr;
    assign rf_wdata   = cur_a[15:0];

    // next-state / command logic
    always @(*) begin
        nstate    = state;
        fifo_pop  = 1'b0;
        wake_req  = 3'b000;
        sleep_req = 3'b000;
        fu_start  = 3'b000;
        case (state)
            S_IDLE: begin
                if (!fifo_empty) begin
                    fifo_pop = 1'b1;
                    wake_req = head_sel;
                    nstate   = S_WAKE;
                end
            end
            S_WAKE: begin
                if (|(fu_active & cur_sel)) begin
                    fu_start = cur_sel;
                    nstate   = S_EXEC;
                end
            end
            S_EXEC: begin
                if (cur_done) begin
                    sleep_req = cur_sel;
                    nstate    = S_RESP;
                end
            end
            S_RESP: begin
                nstate = S_IDLE;
            end
            default: nstate = S_IDLE;
        endcase
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state      <= S_IDLE;
            cur        <= 139'd0;
            resp_valid <= 1'b0;
            resp_data  <= 65'd0;
            resp_unit  <= 2'b00;
        end else begin
            state      <= nstate;
            if (fifo_pop)
                cur <= fifo_head;
            resp_valid <= (state == S_EXEC) && cur_done;
            if ((state == S_EXEC) && cur_done) begin
                resp_unit <= cur_unit;
                case (cur_sel)
                    3'b010:  resp_data <= add_result;
                    3'b001:  resp_data <= {49'd0, alu_result};
                    default: resp_data <= {49'd0, rf_rdata};
                endcase
            end
        end
    end

endmodule
