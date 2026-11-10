`timescale 1ns/1ps
module dot4_unit (
    input  [31:0] a,        // rs1: 4 x int8
    input  [31:0] b,        // rs2: 4 x int8
    input  [31:0] acc,      // old rd value
    output [31:0] result    // new rd value
);
    wire signed [7:0] a0 = a[7:0],   a1 = a[15:8],  a2 = a[23:16],  a3 = a[31:24];
    wire signed [7:0] b0 = b[7:0],   b1 = b[15:8],  b2 = b[23:16],  b3 = b[31:24];

    // Ask Vivado to map each 8x8 multiply onto a DSP48E1 slice.
    // Without this it may build them from LUTs; check the utilisation report.
    (* use_dsp = "yes" *) wire signed [15:0] p0 = a0 * b0;
    (* use_dsp = "yes" *) wire signed [15:0] p1 = a1 * b1;
    (* use_dsp = "yes" *) wire signed [15:0] p2 = a2 * b2;
    (* use_dsp = "yes" *) wire signed [15:0] p3 = a3 * b3;

    // Sign-extend each 16-bit product before adding, so negative products
    // are not treated as large positive numbers.
    wire signed [31:0] s0 = {{16{p0[15]}}, p0};
    wire signed [31:0] s1 = {{16{p1[15]}}, p1};
    wire signed [31:0] s2 = {{16{p2[15]}}, p2};
    wire signed [31:0] s3 = {{16{p3[15]}}, p3};

    assign result = acc + s0 + s1 + s2 + s3;
endmodule
