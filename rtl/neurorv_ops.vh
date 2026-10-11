// =============================================================================
// neurorv_ops.vh - opcodes and function codes of the NeuroRV extensions.
// Single source of truth in Verilog for docs/isa.md. Include it in if_id.v:
//     `include "neurorv_ops.vh"
// Frozen for Milestone 2 (11 Oct 2026). Owner: Hasini.
// =============================================================================
`ifndef NEURORV_OPS_VH
`define NEURORV_OPS_VH

// opcodes (instruction[6:0])
`define OP_CUSTOM0      7'b0001011   // 0x0B: neural-network instructions
`define OP_CUSTOM1      7'b0101011   // 0x2B: hardware-loop setup
`define OP_SYSTEM       7'b1110011   // 0x73: csrrs rd, csr, x0 (counter reads)

// custom-0 funct3 (instruction[14:12]); funct7 must be 7'b0000000
`define F3_DOT4         3'b000
`define F3_RQRELU       3'b001
`define F3_RELU         3'b010
`define F3_ARGMAX       3'b011

// custom-1 funct3
`define F3_LP_SETUP     3'b000

// SYSTEM funct3 for csrrs
`define F3_CSRRS        3'b010

// counter CSR addresses (instruction[31:20])
`define CSR_CYCLE       12'hC00
`define CSR_INSTRET     12'hC02
`define CSR_HPM3_DOT4   12'hC03

`endif
