`timescale 1ns/1ps
// =============================================================================
// neuro_units.v - Custom Neural Processing Hardware Units for NeuroRV EX Stage
// =============================================================================

// 1. DOT4 Unit: 4-lane INT8 signed SIMD dot-product + 32-bit accumulator
module dot4_unit (
    input  [31:0] a,        // rs1: Vector A (4x INT8)
    input  [31:0] b,        // rs2: Vector B (4x INT8)
    input  [31:0] acc,      // rs3/rd: Accumulator (32-bit INT32)
    output [31:0] result    // 32-bit accumulated sum output
);
    wire signed [7:0] a0 = a[7:0],   a1 = a[15:8],  a2 = a[23:16],  a3 = a[31:24];
    wire signed [7:0] b0 = b[7:0],   b1 = b[15:8],  b2 = b[23:16],  b3 = b[31:24];

    wire signed [15:0] p0 = a0 * b0;
    wire signed [15:0] p1 = a1 * b1;
    wire signed [15:0] p2 = a2 * b2;
    wire signed [15:0] p3 = a3 * b3;

    wire signed [31:0] s0 = {{16{p0[15]}}, p0};
    wire signed [31:0] s1 = {{16{p1[15]}}, p1};
    wire signed [31:0] s2 = {{16{p2[15]}}, p2};
    wire signed [31:0] s3 = {{16{p3[15]}}, p3};

    assign result = acc + s0 + s1 + s2 + s3;
endmodule

// 2. Requantisation Unit: Fixed-point scaling (S=24) + ReLU clamping [0, 127]
module requant_unit (
    input  [31:0] acc,      // rs1: 32-bit layer accumulator sum
    input  [31:0] mult,     // rs2: Fixed-point scaling factor M (S = 24 bits)
    output [31:0] result    // Requantized and clamped [0, 127] output
);
    localparam S = 24;
    wire signed [63:0] prod    = $signed(acc) * $signed(mult);
    wire signed [63:0] shifted = prod >>> S;

    assign result = (shifted < 0)   ? 32'd0 :
                    (shifted > 127) ? 32'd127 :
                                      shifted[31:0];
endmodule

// 3. Standalone ReLU Unit
module relu_unit (
    input  [31:0] a,        // rs1: 32-bit signed input value
    output [31:0] result    // Zero-clamped output
);
    assign result = a[31] ? 32'h0 : a;
endmodule

// 4. ARGMAX Unit: Running max tracking for 10-class outputs
module argmax_unit (
    input  [31:0] candidate_val,  // rs1: New score/logit value
    input  [31:0] candidate_idx,  // rs2: Candidate class index (0 to 9)
    input  [31:0] current_acc,    // rs3/rd: Packed {max_val[15:0], max_idx[15:0]}
    output [31:0] result          // Updated packed accumulator
);
    wire signed [15:0] current_max_val = current_acc[31:16];
    wire        [15:0] current_max_idx = current_acc[15:0];
    wire signed [15:0] new_val = candidate_val[15:0];
    wire        [15:0] new_idx = candidate_idx[15:0];

    wire is_greater = (new_val > current_max_val);
    wire [15:0] updated_max_val = is_greater ? new_val : current_max_val;
    wire [15:0] updated_max_idx = is_greater ? new_idx : current_max_idx;

    assign result = {updated_max_val, updated_max_idx};
endmodule