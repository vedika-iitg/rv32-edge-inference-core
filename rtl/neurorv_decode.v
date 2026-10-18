`timescale 1ns/1ps
// =============================================================================
// neurorv_decode.v - decoder for the NeuroRV additions (docs/isa.md).
// Purely combinational: one 32-bit instruction in, one flag per new
// instruction out. Hasini's custom-0/1 logic from rtl/if_id.v (11 Oct), moved
// into its own module so it can be tested alone (tb/tb_decoder.v against
// tests/vectors/decode_vectors.hex from tests/decode_ref.py), plus the counter
// CSR reads and the "reads rd" flag for the third register read port.
// In week 3 IF_ID.v instantiates it and puts the flags into ID/EX.
// Week 2, Hasini.
// =============================================================================
`include "neurorv_ops.vh"

module neurorv_decode (
    input  [31:0] instr,
    output        dot4,          // custom-0 f3 000
    output        rqrelu,        // custom-0 f3 001
    output        relu,          // custom-0 f3 010
    output        argmax,        // custom-0 f3 011
    output        lp_setup,      // custom-1 f3 000
    output        csr_read,      // csrrs rd, {cycle|instret|hpmcounter3}, x0
    output        illegal,       // one of OUR opcodes with a reserved encoding
    output        reads_rd       // needs the third register read port (old rd)
);
    wire [6:0]  opcode = instr[6:0];
    wire [2:0]  funct3 = instr[14:12];
    wire [6:0]  funct7 = instr[31:25];
    wire [4:0]  rs1    = instr[19:15];
    wire [11:0] csr    = instr[31:20];

    wire is_custom0 = (opcode == `OP_CUSTOM0);
    wire is_custom1 = (opcode == `OP_CUSTOM1);
    wire is_system  = (opcode == `OP_SYSTEM);
    wire f7_zero    = (funct7 == 7'b0000000);

    assign dot4     = is_custom0 && f7_zero && (funct3 == `F3_DOT4);
    assign rqrelu   = is_custom0 && f7_zero && (funct3 == `F3_RQRELU);
    assign relu     = is_custom0 && f7_zero && (funct3 == `F3_RELU);
    assign argmax   = is_custom0 && f7_zero && (funct3 == `F3_ARGMAX);
    assign lp_setup = is_custom1 && f7_zero && (funct3 == `F3_LP_SETUP);

    // only "csrrs rd, csr, x0" on our three counters; everything else in
    // SYSTEM (ecall, ebreak, csrrw, other CSRs) is illegal in this core
    assign csr_read = is_system && (funct3 == `F3_CSRRS) && (rs1 == 5'd0) &&
                      (csr == `CSR_CYCLE || csr == `CSR_INSTRET || csr == `CSR_HPM3_DOT4);

    assign illegal  = (is_custom0 && !(dot4 || rqrelu || relu || argmax)) ||
                      (is_custom1 && !lp_setup) ||
                      (is_system  && !csr_read);

    assign reads_rd = dot4 || argmax;
endmodule
