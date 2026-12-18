`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Testbench : tb_workload
// Project   : ECE M216A Fall 2026 final project, Group 1
//
// Deterministic power workload, IDENTICAL for baseline and optimized:
//  * 300 requests, 100 per FU, issued round-robin ALU, ADD, REG
//    (request i: i%3 = 0 ALU, 1 ADD, 2 REG)
//  * ALU opcodes cycle 0..7 (k-th ALU request uses opcode k%8)
//  * REG requests alternate write / read (k-th REG request: write
//    when k is even, read when k is odd)
//  * operands, carry-ins and addresses from $random with fixed
//    seed SEED = 216; fields not used by a unit are set to 0
//  * request-driving policy: req_valid stays asserted, the next
//    request is presented right after the previous one is accepted;
//    valid and all fields are held stable under backpressure
//  * clock period 600 ps (the operating period)
//
// Measurement interval (VCD): from the first rising edge after
// reset release (reset excluded) to the edge at which the 300th
// response is captured; includes all wake-up and execution cycles.
// Results are self-checked, and the number of completed requests
// and elapsed cycles are printed for the energy calculation:
//   E/request = P_avg * (cycles * 600 ps) / completed requests
//
// VCD: workload.vcd, scope tb_workload/dut
// (Genus: read_vcd -vcd_scope tb_workload/dut workload.vcd)
////////////////////////////////////////////////////////////////
module tb_workload;

    localparam CLK_P  = 600;
    localparam N_REQ  = 300;
    localparam SEED   = 216;

    reg         clk, reset_n, req_valid;
    reg  [1:0]  req_unit;
    reg  [2:0]  req_opcode;
    reg  [63:0] req_a, req_b;
    reg  [3:0]  req_addr;
    reg         req_cin, req_write;
    wire        req_ready, resp_valid;
    wire [64:0] resp_data;
    wire [1:0]  resp_unit;

    Project_Top dut (
        .clk(clk), .reset_n(reset_n), .req_valid(req_valid), .req_ready(req_ready),
        .req_unit(req_unit), .req_opcode(req_opcode), .req_a(req_a), .req_b(req_b),
        .req_addr(req_addr), .req_cin(req_cin), .req_write(req_write),
        .resp_valid(resp_valid), .resp_data(resp_data), .resp_unit(resp_unit)
    );

    initial clk = 1'b0;
    always #(CLK_P/2) clk = ~clk;

    // pre-generated request list (stimulus independent of DUT timing)
    reg [1:0]  t_unit [0:N_REQ-1];
    reg [2:0]  t_op   [0:N_REQ-1];
    reg [63:0] t_a    [0:N_REQ-1];
    reg [63:0] t_b    [0:N_REQ-1];
    reg [3:0]  t_addr [0:N_REQ-1];
    reg        t_cin  [0:N_REQ-1];
    reg        t_wr   [0:N_REQ-1];
    reg [64:0] t_exp  [0:N_REQ-1];
    reg [15:0] rf_model [0:15];

    integer seed, i, n_alu, n_reg, n_resp, errors, cyc, cyc_start, cyc_end;
    integer d;
    reg     measuring;
    time    t_start, t_end;

    initial begin
        seed = SEED; n_alu = 0; n_reg = 0;
        for (i = 0; i < 16; i = i + 1) rf_model[i] = 16'd0;
        for (i = 0; i < N_REQ; i = i + 1) begin
            t_a[i] = 64'd0; t_b[i] = 64'd0; t_op[i] = 3'd0;
            t_addr[i] = 4'd0; t_cin[i] = 1'b0; t_wr[i] = 1'b0;
            case (i % 3)
                0: begin                                      // ALU
                    t_unit[i] = 2'b00;
                    t_op[i]   = n_alu % 8;
                    t_a[i]    = {56'd0, $random(seed)} & 64'hFF;
                    t_b[i]    = {56'd0, $random(seed)} & 64'hFF;
                    case (t_op[i])
                        3'd0: d = t_a[i][7:0] + t_b[i][7:0];
                        3'd1: d = t_a[i][7:0] - t_b[i][7:0];
                        3'd2: d = t_a[i][7:0] * t_b[i][7:0];
                        3'd3: d = t_a[i][7:0] & t_b[i][7:0];
                        3'd4: d = t_a[i][7:0] ^ t_b[i][7:0];
                        3'd6: d = 4 * (t_a[i][7:0] - t_b[i][7:0]);
                        default: d = 0;
                    endcase
                    t_exp[i] = {49'd0, d[15:0]};
                    n_alu = n_alu + 1;
                end
                1: begin                                      // ADD
                    t_unit[i] = 2'b01;
                    t_a[i]    = {$random(seed), $random(seed)};
                    t_b[i]    = {$random(seed), $random(seed)};
                    t_cin[i]  = $random(seed);
                    t_exp[i]  = {1'b0, t_a[i]} + {1'b0, t_b[i]} + {64'd0, t_cin[i]};
                end
                default: begin                                // REG
                    t_unit[i] = 2'b10;
                    t_addr[i] = $random(seed);
                    t_wr[i]   = (n_reg % 2 == 0);
                    if (t_wr[i]) begin
                        t_a[i]   = {48'd0, $random(seed)} & 64'hFFFF;
                        t_exp[i] = 65'd0;
                        rf_model[t_addr[i]] = t_a[i][15:0];
                    end else begin
                        t_exp[i] = {49'd0, rf_model[t_addr[i]]};
                    end
                    n_reg = n_reg + 1;
                end
            endcase
        end
    end

    // response checker / interval bookkeeping
    always @(posedge clk) begin
        if (reset_n) cyc = cyc + 1;
        if (reset_n && resp_valid) begin
            if (n_resp >= N_REQ) begin
                errors = errors + 1; $display("[ERROR] extra response");
            end else if ((resp_unit !== t_unit[n_resp]) || (resp_data !== t_exp[n_resp])) begin
                errors = errors + 1;
                $display("[ERROR] resp %0d: got %b/%h exp %b/%h", n_resp, resp_unit, resp_data,
                         t_unit[n_resp], t_exp[n_resp]);
            end
            n_resp = n_resp + 1;
        end
    end

    initial begin
        errors = 0; n_resp = 0; cyc = 0; measuring = 1'b0;
        req_valid = 1'b0; req_unit = 0; req_opcode = 0; req_a = 0; req_b = 0;
        req_addr = 0; req_cin = 0; req_write = 0;
        reset_n = 1'b0;
        repeat (5) @(posedge clk);
        @(negedge clk) reset_n = 1'b1;

        // ---- start of measurement interval ----
        @(posedge clk);
        cyc_start = cyc;
        t_start   = $time;
        $dumpfile("workload.vcd");
        $dumpvars(0, tb_workload.dut);
        #1;

        for (i = 0; i < N_REQ; i = i + 1) begin
            req_valid  = 1'b1;
            req_unit   = t_unit[i];
            req_opcode = t_op[i];
            req_a      = t_a[i];
            req_b      = t_b[i];
            req_addr   = t_addr[i];
            req_cin    = t_cin[i];
            req_write  = t_wr[i];
            @(posedge clk);
            while (req_ready !== 1'b1) @(posedge clk);
            #1;
        end
        req_valid = 1'b0;            // fields keep their last values

        while (n_resp < N_REQ) begin
            @(posedge clk);
            if (cyc - cyc_start > 20000) begin
                errors = errors + 1; $display("[ERROR] timeout"); n_resp = N_REQ;
            end
        end
        cyc_end = cyc;
        t_end   = $time;
        #1;
        $dumpflush;
        $dumpoff;

        $display("=================================================");
        $display(" WORKLOAD (seed %0d): %0d requests issued", SEED, N_REQ);
        $display(" completed requests   = %0d", n_resp);
        $display(" elapsed cycles       = %0d  (%0d ps at %0d ps/cycle)",
                 cyc_end - cyc_start, (cyc_end - cyc_start) * CLK_P, CLK_P);
        $display(" measurement interval = %0t ps .. %0t ps (VCD times)", t_start, t_end);
        $display(" errors               = %0d", errors);
        if (errors == 0) $display(" *** WORKLOAD PASSED ***");
        else             $display(" *** WORKLOAD FAILED ***");
        $display("=================================================");
        $finish;
    end

endmodule
