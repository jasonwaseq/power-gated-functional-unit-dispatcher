`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Testbench : tb_Project_Top
// Project   : ECE M216A Fall 2026 final project, Group 1
//
// Self-checking system testbench. The same file verifies the
// BASELINE and the OPTIMIZED Project_Top (compile one design).
//
// Checking
//  * Scoreboard: every accepted request (req_valid & req_ready at a
//    rising edge) is queued. Every resp_valid edge is compared, in
//    order, against an independent reference model (ALU per the
//    Lab 2 opcode table, 65-bit adder, 16x16 register-file model).
//    Detects wrong data/unit, missing responses (left in queue at
//    the end / watchdog), extra or duplicated responses (response
//    with empty queue) and out-of-order responses (mismatch that
//    matches a later queued request).
//  * Deadlock watchdog: error if requests are outstanding and no
//    response appears for STALL_LIMIT cycles.
//  * Response latency lower bound (no FIFO bypass, 10-cycle wake).
//  * Reset: req_ready = resp_valid = 0 while reset_n = 0; reset
//    cancels all queued/in-service requests (no stale responses)
//    and clears the register file.
//  * Internal protocol checks (disable with +define+NO_INTERNAL_CHECKS
//    for gate-level simulation). Probes the wires fifo_push,
//    fifo_pop, fifo_full, fifo_empty, fu_waking, fu_active,
//    fu_start, fu_done that both designs keep in Project_Top:
//      - FIFO occupancy model vs full/empty, no pop on empty
//        (no bypass), push only when accepted, req_ready rule,
//        accepted - responded = occupancy + in-service
//      - at most one request in service
//      - WAKING lasts exactly 10 cycles and is followed by ACTIVE
//      - start only after a complete, fresh 10-cycle wake-up
//      - one FU at most out of SLEEP; one start at a time
//      - done only after start; FU back in SLEEP after done
//  * Functional coverage bins; any empty bin is reported as an error.
//
// Usage (ModelSim):  vlog <design rtl> tb_Project_Top.v
//                    vsim -c tb_Project_Top -do "run -all"
// Optional: +define+DUMP  writes tb_Project_Top.vcd
////////////////////////////////////////////////////////////////
module tb_Project_Top;

    localparam CLK_P       = 600;     // ps
    localparam WAKE        = 10;
    localparam QMAX        = 8192;
    localparam STALL_LIMIT = 120;     // cycles without a response
    localparam MIN_LAT     = 12;      // accept edge -> response edge
    localparam N_RAND      = 3000;
    localparam MAX_ERR_PRINT = 40;

    localparam [1:0] U_ALU = 2'b00, U_ADD = 2'b01, U_REG = 2'b10;

    // ---------------- DUT ----------------
    reg         clk;
    reg         reset_n;
    reg         req_valid;
    reg  [1:0]  req_unit;
    reg  [2:0]  req_opcode;
    reg  [63:0] req_a, req_b;
    reg  [3:0]  req_addr;
    reg         req_cin, req_write;
    wire        req_ready;
    wire        resp_valid;
    wire [64:0] resp_data;
    wire [1:0]  resp_unit;

    Project_Top dut (
        .clk        (clk),
        .reset_n    (reset_n),
        .req_valid  (req_valid),
        .req_ready  (req_ready),
        .req_unit   (req_unit),
        .req_opcode (req_opcode),
        .req_a      (req_a),
        .req_b      (req_b),
        .req_addr   (req_addr),
        .req_cin    (req_cin),
        .req_write  (req_write),
        .resp_valid (resp_valid),
        .resp_data  (resp_data),
        .resp_unit  (resp_unit)
    );

    initial clk = 1'b0;
    always #(CLK_P/2) clk = ~clk;

    // ---------------- bookkeeping ----------------
    integer errors;
    integer cyc;
    integer seed;
    integer i, j, k;
    integer mj, mk, rk, fk;   // per-process loop variables

    reg [138:0] sb_req     [0:QMAX-1];
    integer     sb_acc_cyc [0:QMAX-1];
    integer     sb_head, sb_tail;      // monotonic counters
    integer     n_acc, n_resp, n_cancel;
    reg [15:0]  rf_model [0:15];
    reg [15:0]  rf_written;            // written since last reset

    integer stall;
    integer lat_min [0:2];
    integer lat_max [0:2];

    // internal-check state
    integer occ;            // FIFO occupancy model
    integer in_service;
    integer wrun   [0:2];   // consecutive WAKING samples
    reg     wready [0:2];   // complete wake-up available
    reg     started[0:2];
    reg     sleep_due[0:2];
    integer start_cyc [0:2];
    integer wstart_cyc[0:2];
    integer ex_min [0:2];
    integer ex_max [0:2];
    integer wk_min [0:2];
    integer wk_max [0:2];
    reg     last_any_waking, last_any_exec;

    // coverage
    integer cov_alu_op [0:7];
    integer cov_add_cout, cov_add_cin, cov_add_fullprop;
    integer cov_rf_wr, cov_rf_rd, cov_rf_overwrite, cov_rf_rd_nonzero;
    integer cov_occ [0:3];
    integer cov_simul, cov_simul_full, cov_bp, cov_b2b, cov_wrap;
    integer cov_rst_wake, cov_rst_exec, cov_rst_pending, cov_rst_full;
    integer cov_same_fu, cov_diff_fu;
    integer cov_wake_ok, cov_start;
    integer n_push, n_resets;
    integer last_acc_cyc;
    reg [1:0] last_resp_unit;
    reg       have_last_resp;

    // ---------------- helpers ----------------
    task err;
        input [8*96-1:0] msg;
        begin
            errors = errors + 1;
            if (errors <= MAX_ERR_PRINT)
                $display("[ERROR] t=%0t cyc=%0d : %0s", $time, cyc, msg);
        end
    endtask

    function [15:0] alu_ref;
        input [2:0] op;
        input [7:0] a, b;
        integer ia, ib, d;
        begin
            ia = a; ib = b;
            case (op)
                3'd0: begin d = ia + ib;         alu_ref = d[15:0]; end
                3'd1: begin d = ia - ib;         alu_ref = d[15:0]; end
                3'd2: begin d = ia * ib;         alu_ref = d[15:0]; end
                3'd3: alu_ref = {8'd0, a & b};
                3'd4: alu_ref = {8'd0, a ^ b};
                3'd6: begin d = 4 * (ia - ib);   alu_ref = d[15:0]; end
                default: alu_ref = 16'd0;        // 101, 111 unused
            endcase
        end
    endfunction

    function [64:0] add_ref;
        input [63:0] a, b;
        input        cin;
        begin
            add_ref = {1'b0, a} + {1'b0, b} + {64'd0, cin};
        end
    endfunction

    // request packing used only inside the TB
    // {unit[138:137], op[136:134], a[133:70], b[69:6], addr[5:2], cin[1], wr[0]}
    function [1:0]  f_unit; input [138:0] r; f_unit = r[138:137]; endfunction
    function [2:0]  f_op;   input [138:0] r; f_op   = r[136:134]; endfunction
    function [63:0] f_a;    input [138:0] r; f_a    = r[133:70];  endfunction
    function [63:0] f_b;    input [138:0] r; f_b    = r[69:6];    endfunction
    function [3:0]  f_addr; input [138:0] r; f_addr = r[5:2];     endfunction
    function        f_cin;  input [138:0] r; f_cin  = r[1];       endfunction
    function        f_wr;   input [138:0] r; f_wr   = r[0];       endfunction

    function integer unit_idx;   // FU vector index: ALU 0, ADD 1, REG 2
        input [1:0] u;
        begin
            unit_idx = (u == U_ALU) ? 0 : (u == U_ADD) ? 1 : 2;
        end
    endfunction

    // Expected response for a queued request. Model-independent part
    // only (used for the out-of-order search): REG returns 'x.
    function [66:0] exp_static;
        input [138:0] r;
        begin
            case (f_unit(r))
                U_ALU:   exp_static = {U_ALU, 49'd0, alu_ref(f_op(r), f_a(r), f_b(r))};
                U_ADD:   exp_static = {U_ADD, add_ref(f_a(r), f_b(r), f_cin(r))};
                default: exp_static = {U_REG, {65{1'bx}}};
            endcase
        end
    endfunction

    reg [138:0] cur_r;
    reg [1:0]   exp_unit;
    reg [64:0]  exp_data;
    reg         ooo;
    integer     lat, u_i;

    task check_response;
        begin
            if (sb_head == sb_tail) begin
                err("unexpected response (extra/duplicate): queue empty");
            end else begin
                cur_r    = sb_req[sb_head % QMAX];
                exp_unit = f_unit(cur_r);
                case (exp_unit)
                    U_ALU: exp_data = {49'd0, alu_ref(f_op(cur_r), f_a(cur_r), f_b(cur_r))};
                    U_ADD: exp_data = add_ref(f_a(cur_r), f_b(cur_r), f_cin(cur_r));
                    default: begin
                        if (f_wr(cur_r)) begin
                            exp_data = 65'd0;
                            rf_model[f_addr(cur_r)] = f_a(cur_r);
                        end else begin
                            exp_data = {49'd0, rf_model[f_addr(cur_r)]};
                        end
                    end
                endcase

                if ((resp_unit !== exp_unit) || (resp_data !== exp_data)) begin
                    ooo = 1'b0;
                    for (mk = sb_head + 1; mk < sb_tail; mk = mk + 1)
                        if ((f_unit(sb_req[mk % QMAX]) != U_REG) &&
                            ({resp_unit, resp_data} === exp_static(sb_req[mk % QMAX])))
                            ooo = 1'b1;
                    if (ooo)
                        err("OUT-OF-ORDER response (matches a later request)");
                    else
                        err("WRONG response data/unit");
                    if (errors <= MAX_ERR_PRINT)
                        $display("        got unit=%b data=%h | exp unit=%b data=%h | req op=%0d a=%h b=%h addr=%0d cin=%b wr=%b",
                                 resp_unit, resp_data, exp_unit, exp_data, f_op(cur_r),
                                 f_a(cur_r), f_b(cur_r), f_addr(cur_r), f_cin(cur_r), f_wr(cur_r));
                end

                // latency (accept edge -> response edge)
                lat = cyc - sb_acc_cyc[sb_head % QMAX];
                u_i = unit_idx(exp_unit);
                if (lat < MIN_LAT) err("response earlier than possible (bypass or short wake-up)");
                if (lat < lat_min[u_i]) lat_min[u_i] = lat;
                if (lat > lat_max[u_i]) lat_max[u_i] = lat;

                // coverage
                case (exp_unit)
                    U_ALU: cov_alu_op[f_op(cur_r)] = cov_alu_op[f_op(cur_r)] + 1;
                    U_ADD: begin
                        if (exp_data[64]) cov_add_cout = cov_add_cout + 1;
                        if (f_cin(cur_r)) cov_add_cin  = cov_add_cin + 1;
                        if (f_cin(cur_r) && ((f_a(cur_r) ^ f_b(cur_r)) == {64{1'b1}}))
                            cov_add_fullprop = cov_add_fullprop + 1;
                    end
                    default: begin
                        if (f_wr(cur_r)) begin
                            cov_rf_wr = cov_rf_wr + 1;
                            if (rf_written[f_addr(cur_r)]) cov_rf_overwrite = cov_rf_overwrite + 1;
                            rf_written[f_addr(cur_r)] = 1'b1;
                        end else begin
                            cov_rf_rd = cov_rf_rd + 1;
                            if (exp_data != 65'd0) cov_rf_rd_nonzero = cov_rf_rd_nonzero + 1;
                        end
                    end
                endcase
                if (have_last_resp) begin
                    if (last_resp_unit == exp_unit) cov_same_fu = cov_same_fu + 1;
                    else                            cov_diff_fu = cov_diff_fu + 1;
                end
                last_resp_unit = exp_unit;
                have_last_resp = 1'b1;

                sb_head = sb_head + 1;
                n_resp  = n_resp + 1;
            end
        end
    endtask

    // ---------------- monitor (one block, fixed order) ----------------
    reg s_valid, s_ready, s_rvalid;
`ifndef NO_INTERNAL_CHECKS
    reg s_push, s_pop, s_full, s_empty;
    reg [2:0] s_wak, s_act, s_start, s_done;
    integer nbusy, nstart;
`endif

    always @(posedge clk) begin
        cyc = cyc + 1;
        s_valid  = req_valid;
        s_ready  = req_ready;
        s_rvalid = resp_valid;

        if (reset_n !== 1'b1) begin
            if (req_ready !== 1'b0) err("req_ready not 0 during reset");
            if (resp_valid !== 1'b0) err("resp_valid not 0 during reset");
        end else begin
            if (s_ready === 1'bx || s_ready === 1'bz) err("req_ready is X/Z");
            if (s_rvalid === 1'bx || s_rvalid === 1'bz) err("resp_valid is X/Z");

            // ---- acceptance ----
            if (s_valid && s_ready) begin
                sb_req[sb_tail % QMAX]     = {req_unit, req_opcode, req_a, req_b,
                                              req_addr, req_cin, req_write};
                sb_acc_cyc[sb_tail % QMAX] = cyc;
                sb_tail = sb_tail + 1;
                n_acc   = n_acc + 1;
                if (last_acc_cyc == cyc - 1) cov_b2b = cov_b2b + 1;
                last_acc_cyc = cyc;
            end
            if (s_valid && !s_ready) cov_bp = cov_bp + 1;

            // ---- response ----
            if (s_rvalid === 1'b1) check_response;

            // ---- watchdog ----
            if (sb_tail != sb_head) begin
                if (s_rvalid === 1'b1) stall = 0;
                else                   stall = stall + 1;
                if (stall > STALL_LIMIT) begin
                    err("DEADLOCK / TIMEOUT: outstanding requests but no response");
                    final_report;
                    $finish;
                end
            end else begin
                stall = 0;
            end

`ifndef NO_INTERNAL_CHECKS
            s_push  = dut.fifo_push;
            s_pop   = dut.fifo_pop;
            s_full  = dut.fifo_full;
            s_empty = dut.fifo_empty;
            s_wak   = dut.fu_waking;
            s_act   = dut.fu_active;
            s_start = dut.fu_start;
            s_done  = dut.fu_done;

            // ---- FIFO / acceptance protocol ----
            if (s_full  !== (occ == 3)) err("fifo_full does not match occupancy model");
            if (s_empty !== (occ == 0)) err("fifo_empty does not match occupancy model");
            if (s_pop && s_empty)        err("pop of an empty FIFO (bypass not allowed)");
            if (s_ready !== (~s_full | s_pop)) err("req_ready != !full | pop");
            if (s_push !== (s_valid & s_ready)) err("fifo_push != req_valid & req_ready");
            if (occ >= 0 && occ <= 3) cov_occ[occ] = cov_occ[occ] + 1;
            if (s_push && s_pop)          cov_simul      = cov_simul + 1;
            if (s_push && s_pop && s_full) cov_simul_full = cov_simul_full + 1;
            if (s_push) begin
                n_push = n_push + 1;
                if (n_push > 3) cov_wrap = cov_wrap + 1;
            end
            if (s_pop && (in_service == 1) && (s_rvalid !== 1'b1))
                err("second request entered service before the first completed");
            occ        = occ + s_push - s_pop;
            in_service = in_service - (s_rvalid === 1'b1) + s_pop;
            if (occ < 0 || occ > 3) err("FIFO occupancy out of range");
            if ((sb_tail - sb_head) != (occ + in_service))
                err("lost/duplicated request: accepted-responded != queued+in-service");

            // ---- power states / execution ----
            nbusy = 0; nstart = 0;
            last_any_waking = |s_wak;
            for (mj = 0; mj < 3; mj = mj + 1) begin
                if (s_wak[mj] && s_act[mj]) err("FU both WAKING and ACTIVE");
                if (s_wak[mj] || s_act[mj]) nbusy = nbusy + 1;
                if (s_start[mj]) nstart = nstart + 1;

                if (s_wak[mj]) begin
                    if (wrun[mj] == 0) wstart_cyc[mj] = cyc - 1;   // wake-start edge n
                    wrun[mj] = wrun[mj] + 1;
                    if (wrun[mj] == WAKE) wready[mj] = 1'b1;
                    if (wrun[mj] >  WAKE) err("WAKING longer than 10 cycles");
                end else if (wrun[mj] != 0) begin
                    if (wrun[mj] != WAKE) err("WAKING shorter than 10 cycles");
                    else begin
                        cov_wake_ok = cov_wake_ok + 1;
                        if (!s_act[mj]) err("FU did not become ACTIVE after 10 WAKING cycles");
                    end
                    wrun[mj] = 0;
                end

                if (s_start[mj]) begin
                    if (!wready[mj])  err("start before a complete 10-cycle wake-up");
                    if (started[mj])  err("start while previous operation in flight");
                    if ((cyc - wstart_cyc[mj]) < WAKE) err("execution began before edge n+10");
                    if ((cyc - wstart_cyc[mj]) < wk_min[mj]) wk_min[mj] = cyc - wstart_cyc[mj];
                    if ((cyc - wstart_cyc[mj]) > wk_max[mj]) wk_max[mj] = cyc - wstart_cyc[mj];
                    wready[mj]    = 1'b0;      // every start needs a new wake-up
                    started[mj]   = 1'b1;
                    start_cyc[mj] = cyc;
                    cov_start    = cov_start + 1;
                end

                if (s_done[mj]) begin
                    if (!started[mj]) err("done without a matching start");
                    else begin
                        if ((cyc - start_cyc[mj]) < ex_min[mj]) ex_min[mj] = cyc - start_cyc[mj];
                        if ((cyc - start_cyc[mj]) > ex_max[mj]) ex_max[mj] = cyc - start_cyc[mj];
                    end
                    started[mj]   = 1'b0;
                    sleep_due[mj] = 1'b1;
                end else if (sleep_due[mj]) begin
                    if (s_act[mj] || s_wak[mj]) err("FU not returned to SLEEP after completion");
                    sleep_due[mj] = 1'b0;
                end
            end
            if (nbusy  > 1) err("more than one FU out of SLEEP");
            if (nstart > 1) err("more than one start asserted");
            last_any_exec = started[0] | started[1] | started[2];
`endif
        end
    end

    // ---------------- asynchronous reset handling ----------------
    always @(negedge reset_n) begin
        n_resets = n_resets + 1;
        if (sb_tail != sb_head) cov_rst_pending = cov_rst_pending + 1;
`ifndef NO_INTERNAL_CHECKS
        if (last_any_waking) cov_rst_wake = cov_rst_wake + 1;
        if (last_any_exec)   cov_rst_exec = cov_rst_exec + 1;
        if (occ == 3)        cov_rst_full = cov_rst_full + 1;
`endif
        n_cancel = n_cancel + (sb_tail - sb_head);
        sb_head  = sb_tail;
        for (rk = 0; rk < 16; rk = rk + 1) rf_model[rk] = 16'd0;
        rf_written = 16'd0;
        stall = 0;
        occ = 0; in_service = 0;
        last_any_waking = 1'b0; last_any_exec = 1'b0;
        for (rk = 0; rk < 3; rk = rk + 1) begin
            wrun[rk] = 0; wready[rk] = 1'b0; started[rk] = 1'b0; sleep_due[rk] = 1'b0;
        end
        have_last_resp = 1'b0;
        #1;
        if (req_ready !== 1'b0)  err("req_ready not 0 immediately after async reset");
        if (resp_valid !== 1'b0) err("resp_valid not 0 immediately after async reset");
    end

    // ---------------- driver ----------------
    reg idle_garbage;   // drive random junk on fields while req_valid = 0

    task scramble_fields;
        begin
            if (idle_garbage) begin
                req_unit   = $random(seed);
                req_opcode = $random(seed);
                req_a      = {$random(seed), $random(seed)};
                req_b      = {$random(seed), $random(seed)};
                req_addr   = $random(seed);
                req_cin    = $random(seed);
                req_write  = $random(seed);
            end
        end
    endtask

    // present a request (call just after a rising edge)
    task present;
        input [1:0]  u;
        input [2:0]  op;
        input [63:0] a, b;
        input [3:0]  addr;
        input        cin, wr;
        begin
            req_valid  = 1'b1;
            req_unit   = u;
            req_opcode = op;
            req_a      = a;
            req_b      = b;
            req_addr   = addr;
            req_cin    = cin;
            req_write  = wr;
        end
    endtask

    // wait until the presented request is accepted (fields held stable)
    task wait_accept;
        begin
            @(posedge clk);
            while (req_ready !== 1'b1) @(posedge clk);
            #1;
            req_valid = 1'b0;
            scramble_fields;
        end
    endtask

    task send;
        input [1:0]  u;
        input [2:0]  op;
        input [63:0] a, b;
        input [3:0]  addr;
        input        cin, wr;
        begin
            present(u, op, a, b, addr, cin, wr);
            wait_accept;
        end
    endtask

    task send_alu;  input [2:0] op; input [7:0] a, b;
        begin send(U_ALU, op, {$random(seed), $random(seed), a}, {$random(seed), $random(seed), b},
                   $random(seed), $random(seed), $random(seed)); end
    endtask
    task send_add;  input [63:0] a, b; input cin;
        begin send(U_ADD, $random(seed), a, b, $random(seed), cin, $random(seed)); end
    endtask
    task send_wr;   input [3:0] addr; input [15:0] d;
        begin send(U_REG, $random(seed), {$random(seed), $random(seed), d}, {$random(seed), $random(seed)},
                   addr, $random(seed), 1'b1); end
    endtask
    task send_rd;   input [3:0] addr;
        begin send(U_REG, $random(seed), {$random(seed), $random(seed)}, {$random(seed), $random(seed)},
                   addr, $random(seed), 1'b0); end
    endtask

    task idle;
        input integer n;
        integer t;
        begin
            req_valid = 1'b0;
            for (t = 0; t < n; t = t + 1) begin
                scramble_fields;
                @(posedge clk);
            end
            #1;
        end
    endtask

    // wait until all accepted requests have been answered
    task drain;
        integer t;
        begin
            t = 0;
            while ((sb_tail != sb_head) && (t < 2000)) begin
                @(posedge clk);
                t = t + 1;
            end
            #1;
            if (sb_tail != sb_head) err("drain timeout: responses missing");
        end
    endtask

    // asynchronous reset asserted 'offset' ps after the call, held
    // 'ncyc' edges, released on a falling edge
    task async_reset;
        input integer offset;
        input integer ncyc;
        begin
            #(offset);
            reset_n   = 1'b0;
            req_valid = 1'b0;
            repeat (ncyc) @(posedge clk);
            @(negedge clk);
            reset_n = 1'b1;
            @(posedge clk);
            #1;
        end
    endtask

    // ---------------- reporting ----------------
    task cov_req;
        input integer v;
        input [8*40-1:0] name;
        begin
            if (v == 0) begin
                errors = errors + 1;
                $display("  [COVERAGE HOLE] %0s", name);
            end else
                $display("  %0s : %0d", name, v);
        end
    endtask

    task final_report;
        begin
            $display("");
            $display("=================================================================");
            $display(" COVERAGE");
            $display("=================================================================");
            for (fk = 0; fk < 8; fk = fk + 1) begin
                case (fk)
                    0: cov_req(cov_alu_op[0], "ALU op 000 A+B");
                    1: cov_req(cov_alu_op[1], "ALU op 001 A-B");
                    2: cov_req(cov_alu_op[2], "ALU op 010 A*B");
                    3: cov_req(cov_alu_op[3], "ALU op 011 A&B");
                    4: cov_req(cov_alu_op[4], "ALU op 100 A^B");
                    5: cov_req(cov_alu_op[5], "ALU op 101 unused");
                    6: cov_req(cov_alu_op[6], "ALU op 110 4*(A-B)");
                    7: cov_req(cov_alu_op[7], "ALU op 111 unused");
                endcase
            end
            cov_req(cov_add_cin,       "ADD with carry-in");
            cov_req(cov_add_cout,      "ADD with carry-out");
            cov_req(cov_add_fullprop,  "ADD carry through all 64 bits");
            cov_req(cov_rf_wr,         "REG writes");
            cov_req(cov_rf_rd,         "REG reads");
            cov_req(cov_rf_overwrite,  "REG overwrites");
            cov_req(cov_rf_rd_nonzero, "REG reads of retained data");
            cov_req(cov_b2b,           "back-to-back accepts");
            cov_req(cov_bp,            "backpressure cycles");
            cov_req(cov_same_fu,       "consecutive requests, same FU");
            cov_req(cov_diff_fu,       "consecutive requests, different FU");
            cov_req(cov_rst_pending,   "resets with outstanding requests");
`ifndef NO_INTERNAL_CHECKS
            cov_req(cov_occ[0],        "FIFO empty (cycles)");
            cov_req(cov_occ[1],        "FIFO 1 entry (cycles)");
            cov_req(cov_occ[2],        "FIFO 2 entries (cycles)");
            cov_req(cov_occ[3],        "FIFO full (cycles)");
            cov_req(cov_simul,         "simultaneous push and pop");
            cov_req(cov_simul_full,    "push accepted while full (pop)");
            cov_req(cov_wrap,          "pushes after pointer wraparound");
            cov_req(cov_wake_ok,       "complete 10-cycle wake-ups");
            cov_req(cov_start,         "FU starts");
            cov_req(cov_rst_wake,      "resets during wake-up");
            cov_req(cov_rst_exec,      "resets during execution");
            cov_req(cov_rst_full,      "resets with FIFO full");
            if (cov_start != cov_wake_ok)
                $display("  note: starts=%0d wake-ups=%0d (difference = wake-ups cut by reset)",
                         cov_start, cov_wake_ok);
`endif
            $display("=================================================================");
            $display(" LATENCY (cycles)");
            $display("   accept->response : ALU %0d..%0d  ADD %0d..%0d  REG %0d..%0d",
                     lat_min[0], lat_max[0], lat_min[1], lat_max[1], lat_min[2], lat_max[2]);
`ifndef NO_INTERNAL_CHECKS
            $display("   wake start->start: ALU %0d..%0d  ADD %0d..%0d  REG %0d..%0d",
                     wk_min[0], wk_max[0], wk_min[1], wk_max[1], wk_min[2], wk_max[2]);
            $display("   FU execution (start edge -> done sampled):");
            $display("                      ALU %0d..%0d  ADD %0d..%0d  REG %0d..%0d",
                     ex_min[0], ex_max[0], ex_min[1], ex_max[1], ex_min[2], ex_max[2]);
`endif
            $display("=================================================================");
            $display(" accepted=%0d responses=%0d canceled_by_reset=%0d resets=%0d cycles=%0d",
                     n_acc, n_resp, n_cancel, n_resets, cyc);
            if (n_acc != n_resp + n_cancel) begin
                errors = errors + 1;
                $display("  [ERROR] accepted != responses + canceled");
            end
            $display(" ERRORS = %0d", errors);
            if (errors == 0) $display(" *** TEST PASSED ***");
            else             $display(" *** TEST FAILED ***");
            $display("=================================================================");
        end
    endtask

    // ---------------- stimulus ----------------
    reg [63:0] ra, rb;
    reg [7:0]  bval [0:5];
    integer    gap, nr, rsel;

    function [63:0] rnd_operand;
        input integer dummy;
        integer p;
        begin
            p = $random(seed) & 7;
            case (p)
                0:       rnd_operand = 64'd0;
                1:       rnd_operand = {64{1'b1}};
                2:       rnd_operand = 64'h8000_0000_0000_0000;
                3:       rnd_operand = {56'd0, $random(seed)} & 64'hFF;
                default: rnd_operand = {$random(seed), $random(seed)};
            endcase
        end
    endfunction

    initial begin
`ifdef DUMP
        $dumpfile("tb_Project_Top.vcd");
        $dumpvars(0, tb_Project_Top);
`endif
        errors = 0; cyc = 0; seed = 32'd216;
        sb_head = 0; sb_tail = 0; n_acc = 0; n_resp = 0; n_cancel = 0;
        stall = 0; occ = 0; in_service = 0; n_push = 0; n_resets = 0;
        last_acc_cyc = -10; have_last_resp = 1'b0; last_resp_unit = 2'b00;
        last_any_waking = 1'b0; last_any_exec = 1'b0; rf_written = 16'd0;
        for (k = 0; k < 16; k = k + 1) rf_model[k] = 16'd0;
        for (k = 0; k < 8; k = k + 1) cov_alu_op[k] = 0;
        for (k = 0; k < 4; k = k + 1) cov_occ[k] = 0;
        for (k = 0; k < 3; k = k + 1) begin
            lat_min[k] = 1 << 30; lat_max[k] = 0;
            ex_min[k]  = 1 << 30; ex_max[k]  = 0;
            wk_min[k]  = 1 << 30; wk_max[k]  = 0;
            wrun[k] = 0; wready[k] = 0; started[k] = 0; sleep_due[k] = 0;
            start_cyc[k] = 0; wstart_cyc[k] = 0;
        end
        cov_add_cout = 0; cov_add_cin = 0; cov_add_fullprop = 0;
        cov_rf_wr = 0; cov_rf_rd = 0; cov_rf_overwrite = 0; cov_rf_rd_nonzero = 0;
        cov_simul = 0; cov_simul_full = 0; cov_bp = 0; cov_b2b = 0; cov_wrap = 0;
        cov_rst_wake = 0; cov_rst_exec = 0; cov_rst_pending = 0; cov_rst_full = 0;
        cov_same_fu = 0; cov_diff_fu = 0; cov_wake_ok = 0; cov_start = 0;
        idle_garbage = 1'b1;

        req_valid = 1'b0; req_unit = 0; req_opcode = 0; req_a = 0; req_b = 0;
        req_addr = 0; req_cin = 0; req_write = 0;

        // ---------- power-on reset (asynchronous, mid-cycle) ----------
        reset_n = 1'b1;
        #(137);
        reset_n = 1'b0;
        repeat (4) @(posedge clk);
        @(negedge clk) reset_n = 1'b1;
        @(posedge clk); #1;

        // ---------- T0: reference model vs. spec boundary table ----------
        $display("T0  reference model vs. ALU boundary table");
        if (alu_ref(3'b010, 8'd255, 8'd255) !== 16'hFE01) err("ref model: 255*255");
        if (alu_ref(3'b000, 8'd255, 8'd255) !== 16'h01FE) err("ref model: 255+255");
        if (alu_ref(3'b001, 8'd0,   8'd255) !== 16'hFF01) err("ref model: 0-255");
        if (alu_ref(3'b110, 8'd0,   8'd255) !== 16'hFC04) err("ref model: 4*(0-255)");
        if (alu_ref(3'b110, 8'd255, 8'd0)   !== 16'h03FC) err("ref model: 4*(255-0)");

        // ---------- T1: single isolated requests (empty FIFO) ----------
        $display("T1  isolated requests, one per unit");
        send_alu(3'b000, 8'd3, 8'd4);      drain; idle(3);
        send_add(64'd5, 64'd6, 1'b1);      drain; idle(3);
        send_wr(4'd1, 16'hBEEF);           drain; idle(3);
        send_rd(4'd1);                     drain; idle(3);
        send_rd(4'd2);                     drain; idle(3);    // reset value 0

        // ---------- T2: ALU, every opcode x boundary operands ----------
        $display("T2  ALU: all opcodes incl. unused, boundary operands");
        send_alu(3'b010, 8'd255, 8'd255);  // FE01
        send_alu(3'b000, 8'd255, 8'd255);  // 01FE
        send_alu(3'b001, 8'd0,   8'd255);  // FF01
        send_alu(3'b110, 8'd0,   8'd255);  // FC04
        send_alu(3'b110, 8'd255, 8'd0);    // 03FC
        bval[0] = 8'd0;   bval[1] = 8'd1;   bval[2] = 8'd127;
        bval[3] = 8'd128; bval[4] = 8'd254; bval[5] = 8'd255;
        for (i = 0; i < 8; i = i + 1)
            for (j = 0; j < 36; j = j + 1)
                send_alu(i, bval[j / 6], bval[j % 6]);
        drain;

        // ---------- T3: adder carry propagation ----------
        $display("T3  ADD: carry-in, carry-out, full carry propagation");
        send_add(64'd0, 64'd0, 1'b0);
        send_add(64'd0, 64'd0, 1'b1);
        send_add({64{1'b1}}, 64'd0, 1'b1);                         // ripple through 64 bits
        send_add({64{1'b1}}, 64'd1, 1'b0);
        send_add({64{1'b1}}, {64{1'b1}}, 1'b1);                    // max + max + 1
        send_add({64{1'b1}}, {64{1'b1}}, 1'b0);
        send_add(64'h8000_0000_0000_0000, 64'h8000_0000_0000_0000, 1'b0);
        send_add(64'h5555_5555_5555_5555, 64'hAAAA_AAAA_AAAA_AAAA, 1'b1);
        send_add(64'h5555_5555_5555_5555, 64'hAAAA_AAAA_AAAA_AAAA, 1'b0);
        send_add(64'hFFFF_FFFF_0000_0000, 64'h0000_0000_FFFF_FFFF, 1'b1);
        send_add(64'h7FFF_FFFF_FFFF_FFFF, 64'd1, 1'b0);
        for (i = 1; i <= 64; i = i + 1)                            // carry out of each bit
            send_add((64'd1 << (i - 1)) | ((64'd1 << (i - 1)) - 1), 64'd1, i[0]);
        for (i = 0; i < 40; i = i + 1)
            send_add({$random(seed), $random(seed)}, {$random(seed), $random(seed)}, $random(seed));
        drain;

        // ---------- T4: register file ----------
        $display("T4  REG: reset values, writes, reads, overwrites, retention");
        for (i = 0; i < 16; i = i + 1) send_rd(i);                       // all zero after reset
        for (i = 0; i < 16; i = i + 1) send_wr(i, 16'hA5A5 ^ (i * 16'h1111));
        for (i = 0; i < 16; i = i + 1) send_rd(i);
        send_wr(4'd0, 16'hFFFF); send_wr(4'd15, 16'h0000);
        send_wr(4'd7, 16'h1234); send_wr(4'd7, 16'h4321);                 // overwrite twice
        send_rd(4'd0); send_rd(4'd15); send_rd(4'd7);
        // retention: REG sleeps while other units run
        for (i = 0; i < 12; i = i + 1) begin
            send_alu(i[2:0], $random(seed), $random(seed));
            send_add({$random(seed), $random(seed)}, {$random(seed), $random(seed)}, i[0]);
        end
        idle(30);
        for (i = 0; i < 16; i = i + 1) send_rd(i);
        drain;

        // ---------- T5: FIFO full / backpressure / wraparound ----------
        $display("T5  FIFO: fill, backpressure, enqueue+dequeue when full, wraparound");
        for (i = 0; i < 24; i = i + 1) begin
            rsel = i % 3;
            if (rsel == 0)      send_alu($random(seed), $random(seed), $random(seed));
            else if (rsel == 1) send_add({$random(seed), $random(seed)}, {$random(seed), $random(seed)}, $random(seed));
            else if (i[0])      send_wr($random(seed), $random(seed));
            else                send_rd($random(seed));
        end
        drain;
        // fill partially (1, then 2) with gaps
        send_alu(3'b000, 8'd1, 8'd1); send_alu(3'b000, 8'd2, 8'd2); idle(5);
        send_alu(3'b000, 8'd3, 8'd3); drain;

        // ---------- T6: consecutive requests to the same / different FU ----------
        $display("T6  consecutive requests: same FU and alternating FUs");
        for (i = 0; i < 6; i = i + 1) send_alu($random(seed), $random(seed), $random(seed));
        for (i = 0; i < 6; i = i + 1) send_add({$random(seed), $random(seed)}, {$random(seed), $random(seed)}, $random(seed));
        for (i = 0; i < 6; i = i + 1) send_wr(i, $random(seed));
        for (i = 0; i < 6; i = i + 1) send_rd(i);
        for (i = 0; i < 6; i = i + 1) begin
            send_alu($random(seed), $random(seed), $random(seed));
            send_add({$random(seed), $random(seed)}, {$random(seed), $random(seed)}, $random(seed));
            send_rd(i);
        end
        drain;

        // ---------- T7: reset during wake-up / execution / FIFO full ----------
        $display("T7  reset during wake-up, during execution, with FIFO full");
        // (a) during wake-up with pending requests; then verify REG cleared
        send_wr(4'd3, 16'hCAFE); drain;
        send_add(64'd1, 64'd2, 1'b0); send_alu(3'b010, 8'd9, 8'd9);
        send_wr(4'd3, 16'h1111); send_rd(4'd3);
`ifndef NO_INTERNAL_CHECKS
        wait (dut.fu_waking != 3'b000);
        @(posedge clk); #1;
        repeat (3) @(posedge clk); #1;
`else
        idle(5);
`endif
        async_reset(CLK_P/3, 3);
        idle(40);                       // no stale responses allowed
        send_rd(4'd3); drain;           // must read 0 (reset clears REG)

        // (b) during execution (start sampled), pending requests behind
        send_wr(4'd4, 16'h7777); drain;
        send_add({64{1'b1}}, 64'd1, 1'b1); send_alu(3'b001, 8'd1, 8'd2); send_rd(4'd4);
`ifndef NO_INTERNAL_CHECKS
        wait (dut.fu_start != 3'b000);
        @(posedge clk); #1;
`else
        idle(12);
`endif
        async_reset(CLK_P/4, 2);
        idle(40);
        send_rd(4'd4); drain;

        // (c) reset while start is being asserted (before the FU samples it)
        send_alu(3'b000, 8'd10, 8'd20); send_add(64'd7, 64'd8, 1'b0);
`ifndef NO_INTERNAL_CHECKS
        wait (dut.fu_start != 3'b000);
        #(CLK_P/8);
`else
        idle(11);
`endif
        reset_n = 1'b0; req_valid = 1'b0;
        repeat (2) @(posedge clk);
        @(negedge clk) reset_n = 1'b1;
        @(posedge clk); #1;
        idle(40);

        // (d) reset with the FIFO full and a request blocked by backpressure
        send_alu(3'b000, 8'd1, 8'd2); send_alu(3'b000, 8'd3, 8'd4);
        send_alu(3'b000, 8'd5, 8'd6); send_alu(3'b000, 8'd7, 8'd8);
        present(U_ADD, 3'd0, 64'd1, 64'd1, 4'd0, 1'b0, 1'b0);
        @(posedge clk);
        while (req_ready !== 1'b0) @(posedge clk);
        #1;
        async_reset(CLK_P/2, 2);        // drops req_valid: blocked request withdrawn
        idle(40);
        if (req_ready !== 1'b1) err("req_ready not 1 after reset release (FIFO not empty?)");
        send_alu(3'b100, 8'hF0, 8'h0F); drain;

        // ---------- T8: randomized traffic with random resets ----------
        $display("T8  randomized sequence: %0d requests, seed 216, random resets", N_RAND);
        for (nr = 0; nr < N_RAND; nr = nr + 1) begin
            rsel = $random(seed) & 3;
            ra = rnd_operand(0);
            rb = rnd_operand(0);
            case (rsel)
                0, 3: send(U_ALU, $random(seed), ra, rb, $random(seed), $random(seed), $random(seed));
                1:    send(U_ADD, $random(seed), ra, rb, $random(seed), $random(seed), $random(seed));
                2:    send(U_REG, $random(seed), ra, rb, $random(seed) & 7, $random(seed), $random(seed));
            endcase
            gap = $random(seed) & 15;
            if (gap >= 13)      idle(5 + ($random(seed) & 31));
            else if (gap >= 9)  idle(1 + ($random(seed) & 3));
            if ((nr % 700) == 350)
                async_reset(1 + (($random(seed) & 32'h7FFF_FFFF) % (CLK_P - 2)), 1 + ($random(seed) & 3));
        end
        drain;
        idle(50);

        final_report;
        $finish;
    end

    // global timeout
    initial begin
        #(64'd400_000_000);
        err("GLOBAL TIMEOUT");
        final_report;
        $finish;
    end

endmodule
