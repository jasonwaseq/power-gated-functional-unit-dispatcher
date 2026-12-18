`timescale 1ps/1ps
////////////////////////////////////////////////////////////////
// Testbench : tb_fu_units
// Project   : ECE M216A Fall 2026 final project, Group 1
//
// Stand-alone self-checking test of the three functional units
// with the common start/done protocol (works for the baseline and
// optimized FUs; latency is measured, not assumed):
//  * fu_alu    : EXHAUSTIVE, all 8 opcodes x 256 x 256 operands
//                (incl. unused opcodes 101/111 -> 0)
//  * fu_adder  : carry-chain corner cases + 20000 random vectors
//  * fu_regfile: reset values, write/read every register, overwrite
// Inputs are held from the start edge and then scrambled right
// after it, which proves each FU captures its operands at the
// start edge. done must be a single-cycle pulse.
////////////////////////////////////////////////////////////////
module tb_fu_units;

    localparam CLK_P = 600;

    reg clk, reset_n;
    initial clk = 1'b0;
    always #(CLK_P/2) clk = ~clk;

    // ALU
    reg         alu_start;
    reg  [7:0]  alu_a, alu_b;
    reg  [2:0]  alu_op;
    wire        alu_done;
    wire [15:0] alu_res;
    // ADD
    reg         add_start;
    reg  [63:0] add_a, add_b;
    reg         add_cin;
    wire        add_done;
    wire [63:0] add_sum;
    wire        add_cout;
    // REG
    reg         rf_start, rf_write;
    reg  [3:0]  rf_addr;
    reg  [15:0] rf_wdata;
    wire        rf_done;
    wire [15:0] rf_rdata;

    fu_alu u_alu (.clk(clk), .reset_n(reset_n), .start(alu_start), .a(alu_a),
                  .b(alu_b), .opcode(alu_op), .done(alu_done), .result(alu_res));
    fu_adder u_add (.clk(clk), .reset_n(reset_n), .start(add_start), .a(add_a),
                    .b(add_b), .cin(add_cin), .done(add_done), .sum(add_sum), .cout(add_cout));
    fu_regfile u_rf (.clk(clk), .reset_n(reset_n), .start(rf_start), .write(rf_write),
                     .addr(rf_addr), .wdata(rf_wdata), .done(rf_done), .rdata(rf_rdata));

    integer errors, checks, seed, i, a, b, op, lat;
    integer lat_alu, lat_add, lat_rf;
    reg [15:0] rf_model [0:15];
    reg [64:0] exp65;

    function [15:0] alu_ref;
        input [2:0] o;
        input [7:0] x, y;
        integer ix, iy, d;
        begin
            ix = x; iy = y;
            case (o)
                3'd0: begin d = ix + iy;       alu_ref = d[15:0]; end
                3'd1: begin d = ix - iy;       alu_ref = d[15:0]; end
                3'd2: begin d = ix * iy;       alu_ref = d[15:0]; end
                3'd3: alu_ref = {8'd0, x & y};
                3'd4: alu_ref = {8'd0, x ^ y};
                3'd6: begin d = 4 * (ix - iy); alu_ref = d[15:0]; end
                default: alu_ref = 16'd0;
            endcase
        end
    endfunction

    // ---- one ALU operation, returns latency ----
    task alu_op_t;
        input [2:0] o;
        input [7:0] x, y;
        begin
            alu_op = o; alu_a = x; alu_b = y; alu_start = 1'b1;
            @(posedge clk); #1;
            alu_start = 1'b0;
            alu_a = $random(seed); alu_b = $random(seed); alu_op = $random(seed);
            lat = 0;
            while (alu_done !== 1'b1 && lat < 10) begin
                @(posedge clk); #1; lat = lat + 1;
            end
            // done is high now (sampled at the next edge)
            checks = checks + 1;
            if (alu_done !== 1'b1) begin
                errors = errors + 1; $display("[ERROR] ALU: no done");
            end else if (alu_res !== alu_ref(o, x, y)) begin
                errors = errors + 1;
                if (errors < 20)
                    $display("[ERROR] ALU op=%b a=%0d b=%0d got %h exp %h", o, x, y, alu_res, alu_ref(o, x, y));
            end
            lat_alu = lat + 1;
            @(posedge clk); #1;
            if (alu_done !== 1'b0) begin errors = errors + 1; $display("[ERROR] ALU done longer than 1 cycle"); end
        end
    endtask

    task add_op_t;
        input [63:0] x, y;
        input        c;
        begin
            add_a = x; add_b = y; add_cin = c; add_start = 1'b1;
            @(posedge clk); #1;
            add_start = 1'b0;
            add_a = {$random(seed), $random(seed)}; add_b = {$random(seed), $random(seed)}; add_cin = $random(seed);
            lat = 0;
            while (add_done !== 1'b1 && lat < 10) begin
                @(posedge clk); #1; lat = lat + 1;
            end
            exp65 = {1'b0, x} + {1'b0, y} + {64'd0, c};
            checks = checks + 1;
            if (add_done !== 1'b1) begin
                errors = errors + 1; $display("[ERROR] ADD: no done");
            end else if ({add_cout, add_sum} !== exp65) begin
                errors = errors + 1;
                if (errors < 20)
                    $display("[ERROR] ADD a=%h b=%h cin=%b got %h exp %h", x, y, c, {add_cout, add_sum}, exp65);
            end
            lat_add = lat + 1;
            @(posedge clk); #1;
            if (add_done !== 1'b0) begin errors = errors + 1; $display("[ERROR] ADD done longer than 1 cycle"); end
        end
    endtask

    task rf_op_t;
        input       w;
        input [3:0] ad;
        input [15:0] d;
        begin
            rf_write = w; rf_addr = ad; rf_wdata = d; rf_start = 1'b1;
            @(posedge clk); #1;
            rf_start = 1'b0;
            lat = 0;
            while (rf_done !== 1'b1 && lat < 10) begin
                @(posedge clk); #1; lat = lat + 1;
            end
            checks = checks + 1;
            if (rf_done !== 1'b1) begin
                errors = errors + 1; $display("[ERROR] REG: no done");
            end else if (!w && (rf_rdata !== rf_model[ad])) begin
                errors = errors + 1;
                $display("[ERROR] REG read r%0d got %h exp %h", ad, rf_rdata, rf_model[ad]);
            end
            if (w) rf_model[ad] = d;
            lat_rf = lat + 1;
            // scramble the (dispatcher-held) controls only after done
            rf_write = $random(seed); rf_addr = $random(seed); rf_wdata = $random(seed);
            @(posedge clk); #1;
            if (rf_done !== 1'b0) begin errors = errors + 1; $display("[ERROR] REG done longer than 1 cycle"); end
        end
    endtask

    initial begin
        errors = 0; checks = 0; seed = 32'd216;
        alu_start = 0; add_start = 0; rf_start = 0;
        alu_a = 0; alu_b = 0; alu_op = 0; add_a = 0; add_b = 0; add_cin = 0;
        rf_write = 0; rf_addr = 0; rf_wdata = 0;
        for (i = 0; i < 16; i = i + 1) rf_model[i] = 16'd0;
        reset_n = 1'b0;
        repeat (3) @(posedge clk);
        @(negedge clk) reset_n = 1'b1;
        @(posedge clk); #1;
        if (alu_done !== 0 || add_done !== 0 || rf_done !== 0) begin
            errors = errors + 1; $display("[ERROR] done not cleared by reset");
        end

        $display("ALU: exhaustive 8 x 256 x 256 ...");
        for (op = 0; op < 8; op = op + 1)
            for (a = 0; a < 256; a = a + 1)
                for (b = 0; b < 256; b = b + 1)
                    alu_op_t(op, a, b);

        $display("ADD: corner cases + 20000 random ...");
        add_op_t(64'd0, 64'd0, 1'b0);
        add_op_t({64{1'b1}}, 64'd0, 1'b1);
        add_op_t({64{1'b1}}, {64{1'b1}}, 1'b1);
        add_op_t(64'h5555_5555_5555_5555, 64'hAAAA_AAAA_AAAA_AAAA, 1'b1);
        add_op_t(64'h8000_0000_0000_0000, 64'h8000_0000_0000_0000, 1'b0);
        for (i = 0; i < 64; i = i + 1)
            add_op_t((64'd1 << i) - 1, 64'd1, 1'b0);
        for (i = 0; i < 20000; i = i + 1)
            add_op_t({$random(seed), $random(seed)}, {$random(seed), $random(seed)}, $random(seed));

        $display("REG: reset values, write/read all, overwrite ...");
        for (i = 0; i < 16; i = i + 1) rf_op_t(1'b0, i, 16'd0);
        for (i = 0; i < 16; i = i + 1) rf_op_t(1'b1, i, $random(seed));
        for (i = 0; i < 16; i = i + 1) rf_op_t(1'b0, i, 16'd0);
        for (i = 0; i < 16; i = i + 1) rf_op_t(1'b1, i, ~rf_model[i]);
        for (i = 0; i < 16; i = i + 1) rf_op_t(1'b0, i, 16'd0);
        // async reset clears the register file
        #(CLK_P/3) reset_n = 1'b0;
        for (i = 0; i < 16; i = i + 1) rf_model[i] = 16'd0;
        @(negedge clk) reset_n = 1'b1;
        @(posedge clk); #1;
        for (i = 0; i < 16; i = i + 1) rf_op_t(1'b0, i, 16'd0);

        $display("=================================================");
        $display(" FU execution latency (start edge -> done sampled)");
        $display("   ALU = %0d   ADD = %0d   REG = %0d cycles", lat_alu, lat_add, lat_rf);
        $display(" checks = %0d   errors = %0d", checks, errors);
        if (errors == 0) $display(" *** FU UNIT TEST PASSED ***");
        else             $display(" *** FU UNIT TEST FAILED ***");
        $display("=================================================");
        $finish;
    end

endmodule
