`timescale 1ns/1ps
// =============================================================================
// argmax_unit.v - one step of ARGMAX (docs/isa.md, custom-0 funct3 011).
//
//   argmax rd, rs1, rs2
//     rd holds {max_val[15:0], max_idx[15:0]}       (old rd = third read port)
//     if int16(rs1[15:0]) > int16(rd[31:16])  then rd = {rs1[15:0], rs2[15:0]}
//     else rd is unchanged
//
// Software starts with rd = 0x80000000 (value -32768, index 0), runs one
// argmax per output score (10 for MNIST), and the answer is rd & 0xFFFF.
// The compare is STRICT (>), so on a tie the first index stays, the same
// rule as numpy.argmax in the golden model.
// 16 bits are enough: our 10 output scores range from -21,575 to 18,845
// (measured on the test set, 10 Oct audit).
// One cycle, combinational. Week 2, Bhuvana. Test: tb/tb_argmax.v.
// =============================================================================
module argmax_unit (
    input  [31:0] cur,              // old rd: {max_val, max_idx}
    input  [31:0] score,            // rs1: candidate score in bits 15:0
    input  [31:0] idx,              // rs2: candidate index in bits 15:0
    output [31:0] next              // new rd
);
    wire better = $signed(score[15:0]) > $signed(cur[31:16]);
    assign next = better ? {score[15:0], idx[15:0]} : cur;
endmodule
