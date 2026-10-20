`timescale 1ns/1ps
// =============================================================================
// requant_relu.v - the requantise + ReLU instructions (docs/isa.md, custom-0).
//
//   rqrelu rd, rs1, rs2   rd = clamp((rs1 * int16(rs2[15:0])) >>> 24, 0, 127)
//   relu   rd, rs1        rd = (rs1 < 0) ? 0 : rs1
//
// Why rqrelu exists: after a hidden neuron's 784 multiply-adds, the 32-bit sum
// must be scaled back to an int8 activation for the next layer. In plain RV32I
// that is a software multiply (__mulsi3, about 35 instructions in a loop),
// a shift, and two compares. Here it is one instruction.
//
// Why TWO cycles: a 32 x 16 signed multiply followed by a 64-bit shift and two
// compares is too long a path for one 10 ns cycle (estimate; Vivado will tell).
// So the product is registered (cycle E1) and shift + clamp happen in cycle E2.
//   E1: start = 1, acc and mult on the inputs -> prod is captured at the edge
//   E2: result is valid (combinational from prod)
// In week 3 the core holds the pipeline for one cycle (ex_busy) during E1.
//
// Why rs2 is 16 bits (week 2 decision, update docs/isa.md): our multiplier is
// M = 9252, which fits easily, and 32 x 16 needs 2 DSP48 slices instead of 4
// for 32 x 32, keeping the whole design inside the "<= 8 DSPs" goal (DOT4 uses 4).
// Week 2, Bhuvana. Test: tb/tb_requant_relu.v (10,028 golden vectors).
// =============================================================================
module requant_relu #(
    parameter SHIFT = 24
) (
    input             clk,
    input             start,        // E1: rqrelu in EX (not squashed)
    input      [31:0] acc,          // rs1: 32-bit accumulator from dot4
    input      [31:0] mult,         // rs2: only bits 15:0 are used (signed)
    output     [31:0] result        // valid in E2: 0..127
);
    (* use_dsp = "yes" *)
    reg signed [47:0] prod;         // 32 x 16 signed product fits in 48 bits
    always @(posedge clk)
        if (start) prod <= $signed(acc) * $signed(mult[15:0]);

    // >>> on a signed value is an arithmetic shift: it rounds toward minus
    // infinity, exactly like Python's >> in m5_golden.py
    wire signed [47:0] shifted = prod >>> SHIFT;
    assign result = (shifted < 0)   ? 32'd0   :
                    (shifted > 127) ? 32'd127 : {25'd0, shifted[6:0]};
endmodule

// relu rd, rs1 - one cycle, no multiplier
module relu_unit (
    input  [31:0] x,
    output [31:0] y
);
    assign y = x[31] ? 32'd0 : x;
endmodule
