`timescale 1ns/1ps

module argmax_unit (
    input  [31:0] cur,              // old rd: {max_val, max_idx}
    input  [31:0] score,            // rs1: candidate score in bits 15:0
    input  [31:0] idx,              // rs2: candidate index in bits 15:0
    output [31:0] next              // new rd
);
    wire better = $signed(score[15:0]) > $signed(cur[31:16]);
    assign next = better ? {score[15:0], idx[15:0]} : cur;
endmodule
