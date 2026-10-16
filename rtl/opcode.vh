`ifndef NEURORV_OPCODE_VH
`define NEURORV_OPCODE_VH

// Reuse the frozen NeuroRV instruction definitions.
`include "neurorv_ops.vh"

// Standard RV32I branch funct3 values
`define BEQ   3'b000
`define BNE   3'b001
`define BLT   3'b100
`define BGE   3'b101
`define BLTU  3'b110
`define BGEU  3'b111

// Standard RV32I ALU funct3 values
`define ADD   3'b000
`define SLL   3'b001
`define SLT   3'b010
`define SLTU  3'b011
`define XOR   3'b100
`define SR    3'b101
`define OR    3'b110
`define AND   3'b111

// Store funct3 values
`define SB    3'b000
`define SH    3'b001
`define SW    3'b010

// Load funct3 values
`define LB    3'b000
`define LH    3'b001
`define LW    3'b010
`define LBU   3'b100
`define LHU   3'b101

`endif
