`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Module : Project_Top  (BASELINE)
// Project: ECE M216A Fall 2026 final project, Group 1
//
// Request FIFO (3 x 139) -> dispatcher -> {ADD, ALU, REG} with a
// per-FU logical power controller (10-cycle wake-up).
//
// Hierarchy (kept for per-block reporting):
//   u_fifo  req_fifo      u_disp  dispatcher    u_pwr  power_ctrl
//   u_add   fu_adder      u_alu   fu_alu        u_rf   fu_regfile
// "Other logic" = req_ready / push glue in this module.
////////////////////////////////////////////////////////////////
module Project_Top (
    input  wire        clk, reset_n,
    input  wire        req_valid,
    output wire        req_ready,
    input  wire [1:0]  req_unit,
    input  wire [2:0]  req_opcode,
    input  wire [63:0] req_a, req_b,
    input  wire [3:0]  req_addr,
    input  wire        req_cin, req_write,
    output wire        resp_valid,
    output wire [64:0] resp_data,
    output wire [1:0]  resp_unit
);

    localparam FIFO_DEPTH  = 3;
    localparam WAKE_CYCLES = 10;
    localparam PAYLOAD_W   = 139;

    // ---------------- FIFO ----------------
    wire                 fifo_push, fifo_pop, fifo_full, fifo_empty;
    wire [PAYLOAD_W-1:0] fifo_din, fifo_head;

    assign fifo_din  = {req_unit, req_opcode, req_a, req_b,
                        req_addr, req_cin, req_write};
    assign req_ready = reset_n & (~fifo_full | fifo_pop);
    assign fifo_push = req_valid & req_ready;

    req_fifo #(.WIDTH(PAYLOAD_W), .DEPTH(FIFO_DEPTH)) u_fifo (
        .clk      (clk),
        .reset_n  (reset_n),
        .push     (fifo_push),
        .pop      (fifo_pop),
        .data_in  (fifo_din),
        .data_out (fifo_head),
        .full     (fifo_full),
        .empty    (fifo_empty)
    );

    // ---------------- power controller ----------------
    wire [2:0] wake_req, sleep_req, fu_active, fu_waking;

    power_ctrl #(.NUM_FU(3), .WAKE_CYCLES(WAKE_CYCLES)) u_pwr (
        .clk       (clk),
        .reset_n   (reset_n),
        .wake_req  (wake_req),
        .sleep_req (sleep_req),
        .fu_active (fu_active),
        .fu_waking (fu_waking)
    );

    // ---------------- dispatcher ----------------
    wire [2:0]  fu_start, fu_done;
    wire [63:0] add_a, add_b, add_sum;
    wire        add_cin, add_cout;
    wire [7:0]  alu_a, alu_b;
    wire [2:0]  alu_opcode;
    wire [15:0] alu_result;
    wire        rf_write;
    wire [3:0]  rf_addr;
    wire [15:0] rf_wdata, rf_rdata;

    dispatcher u_disp (
        .clk        (clk),
        .reset_n    (reset_n),
        .fifo_empty (fifo_empty),
        .fifo_head  (fifo_head),
        .fifo_pop   (fifo_pop),
        .wake_req   (wake_req),
        .sleep_req  (sleep_req),
        .fu_active  (fu_active),
        .fu_start   (fu_start),
        .add_a      (add_a),
        .add_b      (add_b),
        .add_cin    (add_cin),
        .alu_a      (alu_a),
        .alu_b      (alu_b),
        .alu_opcode (alu_opcode),
        .rf_write   (rf_write),
        .rf_addr    (rf_addr),
        .rf_wdata   (rf_wdata),
        .fu_done    (fu_done),
        .add_result ({add_cout, add_sum}),
        .alu_result (alu_result),
        .rf_rdata   (rf_rdata),
        .resp_valid (resp_valid),
        .resp_data  (resp_data),
        .resp_unit  (resp_unit)
    );

    // ---------------- functional units ----------------
    fu_alu u_alu (
        .clk     (clk),
        .reset_n (reset_n),
        .start   (fu_start[0]),
        .a       (alu_a),
        .b       (alu_b),
        .opcode  (alu_opcode),
        .done    (fu_done[0]),
        .result  (alu_result)
    );

    fu_adder u_add (
        .clk     (clk),
        .reset_n (reset_n),
        .start   (fu_start[1]),
        .a       (add_a),
        .b       (add_b),
        .cin     (add_cin),
        .done    (fu_done[1]),
        .sum     (add_sum),
        .cout    (add_cout)
    );

    fu_regfile u_rf (
        .clk     (clk),
        .reset_n (reset_n),
        .start   (fu_start[2]),
        .write   (rf_write),
        .addr    (rf_addr),
        .wdata   (rf_wdata),
        .done    (fu_done[2]),
        .rdata   (rf_rdata)
    );

endmodule
