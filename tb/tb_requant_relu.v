`timescale 1ns/1ps
// =============================================================================
// tb_requant_relu.v - Testbench for requantisation and ReLU units
//
// Verifies:
//   1. requant_unit / requant_relu against B1-B3 golden model (m5_golden.py)
//      and docs/isa.md edge cases.
//   2. relu_unit against docs/isa.md specification and insn_check.c.
//
// Usage:
//   iverilog -o sim_out/tb_rq tb/tb_requant_relu.v rtl/requant_relu.v
//   vvp sim_out/tb_rq
// =============================================================================

module tb_requant_relu;

    reg  signed [31:0] rq_acc;
    reg  signed [31:0] rq_mult;
    wire        [31:0] rq_result;

    reg  signed [31:0] relu_a;
    wire        [31:0] relu_result;

    // Instantiate DUTs
    requant_unit u_rq (
        .acc   (rq_acc),
        .mult  (rq_mult),
        .result(rq_result)
    );

    relu_unit u_relu (
        .a     (relu_a),
        .result(relu_result)
    );

    integer errors = 0;
    integer vector_num = 0;

    // Check task for requant_unit
    task check_rq(
        input [8*24-1:0] test_name,
        input signed [31:0] acc,
        input signed [31:0] mult,
        input [31:0] expected
    );
        begin
            vector_num = vector_num + 1;
            rq_acc  = acc;
            rq_mult = mult;
            #1;
            if (rq_result !== expected) begin
                errors = errors + 1;
                $display("FAIL: vector %0d (%0s): acc=%0d (0x%08h), mult=%0d -> got=%0d (0x%08h), want=%0d (0x%08h)",
                         vector_num, test_name, acc, acc, mult, rq_result, rq_result, expected, expected);
            end else begin
                $display("PASS: vector %0d (%0s): acc=%0d, mult=%0d -> got=%0d",
                         vector_num, test_name, acc, mult, rq_result);
            end
        end
    endtask

    // Check task for relu_unit
    task check_relu(
        input [8*24-1:0] test_name,
        input signed [31:0] a_val,
        input [31:0] expected
    );
        begin
            vector_num = vector_num + 1;
            relu_a = a_val;
            #1;
            if (relu_result !== expected) begin
                errors = errors + 1;
                $display("FAIL: vector %0d (%0s): a=%0d (0x%08h) -> got=%0d (0x%08h), want=%0d (0x%08h)",
                         vector_num, test_name, a_val, a_val, relu_result, relu_result, expected, expected);
            end else begin
                $display("PASS: vector %0d (%0s): a=%0d -> got=%0d",
                         vector_num, test_name, a_val, relu_result);
            end
        end
    endtask

    // Random test variables
    integer r_idx;
    reg signed [31:0] rand_acc;
    reg signed [63:0] ref_prod;
    reg signed [63:0] ref_shift;
    reg [31:0] ref_expected;
    integer rand_errors = 0;

    initial begin
        $display("=================================================");
        $display("Running tb_requant_relu: B1-B3 Golden Vectors");
        $display("=================================================");

        // ---------------------------------------------------------------------
        // Section 1: Requant + ReLU golden vectors from m5_golden.py (M=9252, S=24)
        // ---------------------------------------------------------------------
        check_rq("rq: zero",              32'sd0,           32'sd9252, 32'd0);
        check_rq("rq: neg -1000",         -32'sd1000,       32'sd9252, 32'd0);
        check_rq("rq: small pos 100",     32'sd100,         32'sd9252, 32'd0);
        check_rq("rq: small pos 200",     32'sd200,         32'sd9252, 32'd0);
        check_rq("rq: mid pos 100000",    32'sd100000,      32'sd9252, 32'd55);
        check_rq("rq: mid pos 123456",    32'sd123456,      32'sd9252, 32'd68);
        check_rq("rq: max pos sat",       32'sh7FFFFFFF,    32'sd9252, 32'd127);
        check_rq("rq: min neg boundary",  -32'sd2147483648, 32'sd9252, 32'd0);

        // ---------------------------------------------------------------------
        // Section 2: Requant + ReLU exact edge boundaries from docs/isa.md
        // ---------------------------------------------------------------------
        check_rq("rq: bound shift 127",   32'sd232110,      32'sd9252, 32'd127);
        check_rq("rq: bound shift 128",   32'sd232111,      32'sd9252, 32'd127);
        check_rq("rq: bound shift 0",     32'sd1813,        32'sd9252, 32'd0);
        check_rq("rq: bound shift 1",     32'sd1814,        32'sd9252, 32'd1);
        check_rq("rq: bound neg -1",      -32'sd1,          32'sd9252, 32'd0);

        // ---------------------------------------------------------------------
        // Section 3: Standalone ReLU golden vectors from docs/isa.md & insn_check.c
        // ---------------------------------------------------------------------
        check_relu("relu: negative -5",   -32'sd5,          32'd0);
        check_relu("relu: zero",          32'sd0,           32'd0);
        check_relu("relu: positive 100",  32'sd100,         32'd100);
        check_relu("relu: min neg",       -32'sd2147483648, 32'd0);
        check_relu("relu: max pos",       32'sh7FFFFFFF,    32'sh7FFFFFFF);
        check_relu("relu: negative -1",   -32'sd1,          32'd0);
        check_relu("relu: positive 1",    32'sd1,           32'd1);

        // ---------------------------------------------------------------------
        // Section 4: 1000 pseudo-random stress vectors for requant_unit
        // ---------------------------------------------------------------------
        for (r_idx = 0; r_idx < 1000; r_idx = r_idx + 1) begin
            rand_acc = $random;
            ref_prod = $signed(rand_acc) * $signed(32'sd9252);
            ref_shift = ref_prod >>> 24;
            if (ref_shift < 0)
                ref_expected = 32'd0;
            else if (ref_shift > 127)
                ref_expected = 32'd127;
            else
                ref_expected = ref_shift[31:0];

            rq_acc  = rand_acc;
            rq_mult = 32'sd9252;
            #1;
            if (rq_result !== ref_expected) begin
                errors = errors + 1;
                rand_errors = rand_errors + 1;
                if (rand_errors <= 5)
                    $display("FAIL: random case %0d: acc=%0d -> got=%0d, want=%0d",
                             r_idx, rand_acc, rq_result, ref_expected);
            end
        end

        // ---------------------------------------------------------------------
        // Summary
        // ---------------------------------------------------------------------
        $display("=================================================");
        if (errors == 0) begin
            $display("PASS: all %0d golden vectors and 1000 random cases passed", vector_num);
        end else begin
            $display("FAIL: %0d errors out of %0d tests", errors, vector_num + 1000);
        end
        $display("=================================================");
        $finish;
    end

endmodule
