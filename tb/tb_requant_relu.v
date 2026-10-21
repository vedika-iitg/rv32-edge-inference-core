`timescale 1ns/1ps
// =============================================================================
// tb_requant_relu.v - Testbench for requantisation and ReLU units
//
// Verifies rtl/requant_relu.v (Bhuvana, B3):
//   1. requant_relu (rqrelu, 2 cycles: start in E1, result valid in E2)
//      - all golden vectors from tests/gen_m5_vectors.py (B1-B2, m5_golden.py)
//      - hand-picked edge cases from docs/isa.md (sections 2 and 3 below)
//      - 1000 pseudo-random accumulators with M = 9252
//   2. relu_unit (1 cycle) against its golden vectors and docs/isa.md
//
// Usage:
//   python3 tests/gen_m5_vectors.py
//   iverilog -o sim_out/tb_rq tb/tb_requant_relu.v rtl/requant_relu.v
//   vvp sim_out/tb_rq
// Prints one PASS or FAIL line (tools/check_all.sh reads it); failures are
// listed one per line before it.
// =============================================================================
module tb_requant_relu;

    reg clk = 0;
    always #5 clk = ~clk;

    reg         rq_start = 0;
    reg  [31:0] rq_acc, rq_mult;
    wire [31:0] rq_result;

    reg  [31:0] relu_a;
    wire [31:0] relu_result;

    requant_relu u_rq (
        .clk   (clk),
        .start (rq_start),
        .acc   (rq_acc),
        .mult  (rq_mult),
        .result(rq_result)
    );

    relu_unit u_relu (
        .x(relu_a),
        .y(relu_result)
    );

    integer errors = 0;
    integer n_rq = 0, n_relu = 0;

    // One rqrelu: inputs and start in E1, result read in E2. The inputs are
    // changed to junk in E2, as the core may do, to prove the product was
    // captured at the end of E1.
    task run_rq(
        input [8*24-1:0] test_name,
        input [31:0] acc,
        input [31:0] mult,
        input [31:0] expected
    );
        begin
            @(negedge clk); rq_acc = acc; rq_mult = mult; rq_start = 1;   // E1
            @(negedge clk); rq_start = 0;                                  // E2
            rq_acc = 32'hDEADBEEF; rq_mult = 32'hDEADBEEF;
            #1;
            n_rq = n_rq + 1;
            if (rq_result !== expected) begin
                errors = errors + 1;
                if (errors <= 10)
                    $display("RQRELU MISMATCH (%0s): acc=%0d (0x%08h), mult=%0d -> got %0d, want %0d",
                             test_name, $signed(acc), acc, $signed(mult), rq_result, expected);
            end
        end
    endtask

    task run_relu(
        input [8*24-1:0] test_name,
        input [31:0] a_val,
        input [31:0] expected
    );
        begin
            relu_a = a_val;
            #1;
            n_relu = n_relu + 1;
            if (relu_result !== expected) begin
                errors = errors + 1;
                if (errors <= 10)
                    $display("RELU MISMATCH (%0s): a=%0d (0x%08h) -> got 0x%08h, want 0x%08h",
                             test_name, $signed(a_val), a_val, relu_result, expected);
            end
        end
    endtask

    // golden vector files: rqrelu = (acc, mult, result) triples, relu = (x, y) pairs
    reg [31:0] rq_vec   [0:3*20000-1];
    reg [31:0] relu_vec [0:2*5000-1];

    integer i, r_idx;
    reg signed [31:0] rand_acc;
    reg signed [63:0] ref_prod, ref_shift;
    reg        [31:0] ref_expected;

    initial begin
        // ---------------------------------------------------------------------
        // Section 1: golden vectors generated from m5_golden.py (B1-B2)
        // ---------------------------------------------------------------------
        for (i = 0; i < 60000; i = i + 1) rq_vec[i]   = 32'hxxxxxxxx;
        for (i = 0; i < 10000; i = i + 1) relu_vec[i] = 32'hxxxxxxxx;
        $readmemh("tests/vectors/rqrelu_vectors.hex", rq_vec);
        $readmemh("tests/vectors/relu_vectors.hex", relu_vec);
        for (i = 0; rq_vec[i] !== 32'hxxxxxxxx; i = i + 3)
            run_rq("golden", rq_vec[i], rq_vec[i+1], rq_vec[i+2]);
        for (i = 0; relu_vec[i] !== 32'hxxxxxxxx; i = i + 2)
            run_relu("golden", relu_vec[i], relu_vec[i+1]);
        if (n_rq == 0 || n_relu == 0) begin
            errors = errors + 1;
            $display("NO VECTORS: run python3 tests/gen_m5_vectors.py from the repo root");
        end

        // ---------------------------------------------------------------------
        // Section 2: rqrelu with M = 9252, S = 24 (values from m5_golden.py)
        // ---------------------------------------------------------------------
        run_rq("rq: zero",              32'sd0,           32'sd9252, 32'd0);
        run_rq("rq: neg -1000",         -32'sd1000,       32'sd9252, 32'd0);
        run_rq("rq: small pos 100",     32'sd100,         32'sd9252, 32'd0);
        run_rq("rq: small pos 200",     32'sd200,         32'sd9252, 32'd0);
        run_rq("rq: mid pos 100000",    32'sd100000,      32'sd9252, 32'd55);
        run_rq("rq: mid pos 123456",    32'sd123456,      32'sd9252, 32'd68);
        run_rq("rq: max pos sat",       32'sh7FFFFFFF,    32'sd9252, 32'd127);
        run_rq("rq: min neg boundary",  -32'sd2147483648, 32'sd9252, 32'd0);

        // ---------------------------------------------------------------------
        // Section 3: exact boundaries from docs/isa.md
        // ---------------------------------------------------------------------
        run_rq("rq: bound shift 127",   32'sd232110,      32'sd9252, 32'd127);
        run_rq("rq: bound shift 128",   32'sd232111,      32'sd9252, 32'd127);
        run_rq("rq: bound shift 0",     32'sd1813,        32'sd9252, 32'd0);
        run_rq("rq: bound shift 1",     32'sd1814,        32'sd9252, 32'd1);
        run_rq("rq: bound neg -1",      -32'sd1,          32'sd9252, 32'd0);
        // bits 31:16 of rs2 are ignored (docs/isa.md): same answer as M = 9252
        run_rq("rq: rs2 high bits",     32'sd100000,      32'hABCD0000 | 32'd9252, 32'd55);

        // ---------------------------------------------------------------------
        // Section 4: ReLU edge cases from docs/isa.md and insn_check.c
        // ---------------------------------------------------------------------
        run_relu("relu: negative -5",   -32'sd5,          32'd0);
        run_relu("relu: zero",          32'sd0,           32'd0);
        run_relu("relu: positive 100",  32'sd100,         32'd100);
        run_relu("relu: min neg",       -32'sd2147483648, 32'd0);
        run_relu("relu: max pos",       32'sh7FFFFFFF,    32'sh7FFFFFFF);
        run_relu("relu: negative -1",   -32'sd1,          32'd0);
        run_relu("relu: positive 1",    32'sd1,           32'd1);

        // ---------------------------------------------------------------------
        // Section 5: 1000 pseudo-random accumulators, reference computed here
        // ---------------------------------------------------------------------
        for (r_idx = 0; r_idx < 1000; r_idx = r_idx + 1) begin
            rand_acc  = $random;
            ref_prod  = rand_acc * 64'sd9252;
            ref_shift = ref_prod >>> 24;
            if (ref_shift < 0)        ref_expected = 32'd0;
            else if (ref_shift > 127) ref_expected = 32'd127;
            else                      ref_expected = ref_shift[31:0];
            run_rq("random", rand_acc, 32'sd9252, ref_expected);
        end

        if (errors == 0) $display("PASS: %0d rqrelu + %0d relu cases (golden vectors, edge cases, 1000 random)", n_rq, n_relu);
        else             $display("FAIL: %0d errors in %0d rqrelu + %0d relu cases", errors, n_rq, n_relu);
        $finish;
    end

endmodule
