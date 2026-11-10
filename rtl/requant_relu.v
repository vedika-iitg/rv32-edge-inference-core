`timescale 1ns/1ps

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
