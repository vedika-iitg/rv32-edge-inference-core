`timescale 1ns/1ps
// =============================================================================
// IF_ID.v - stage 1 of the course core: instruction fetch + decode + ID/EX register.
// The course skeleton (Ritu235/3-Stage-Pipeline, Lab 2) with every TODO filled in.
// Week 3 (Hasini): the NeuroRV decoder (rtl/neurorv_decode.v) runs next to
// the base decoder, and its flags travel down ID/EX with the base controls.
//
// Facts worth knowing for the viva:
//   - The IMEM is a synchronous BRAM, so the word arriving now belongs to the
//     PC sent LAST cycle; that PC is inst_fetch_pc (registered in wb.v).
//   - While stall_read is 1 (reset, stall) a NOP is decoded instead.
//   - Registers are NOT read here: src1/src2/rd numbers go into ID/EX and the
//     register file is read in EX (pipeline.v).
// =============================================================================
module IF_ID
#(
    parameter [31:0] RESET = 32'h0000_0000
)
(
    input                   clk,
    input                   reset,
    input                   stall,

    input                   inst_mem_is_valid,
    input  [31:0]           inst_mem_read_data,

    input                   stall_read_i,
    input                   ex_busy_i,      // week 3 (D1): hold ID/EX while EX is busy
    input  [31:0]           inst_fetch_pc,
    input  [31:0]           instruction_i,

    input                   wb_stall,
    input                   wb_alu_to_reg,
    input                   wb_mem_to_reg,
    input  [4:0]            wb_dest_reg_sel,
    input  [31:0]           wb_result,
    input  [31:0]           wb_read_data,

    input  [1:0]            inst_mem_offset,
    output [31:0] execute_immediate_w,
    output        immediate_sel_w,
    output        alu_w,
    output        lui_w,
    output        jal_w,
    output        jalr_w,
    output        branch_w,
    output        mem_write_w,
    output        mem_to_reg_w,
    output        arithsubtype_w,
    output [31:0] pc_w,
    output [4:0]  src1_select_w,
    output [4:0]  src2_select_w,
    output [4:0]  dest_reg_sel_w,
    output [2:0]  alu_operation_w,
    output        illegal_inst_w,
    // week 3: NeuroRV flags for the instruction now in EX (docs/isa.md)
    output        dot4_w,
    output        rqrelu_w,
    output        relu_w,
    output        argmax_w,
    output        lp_setup_w,
    output        csr_read_w,
    output        valid_w,          // 1 = a real instruction, 0 = reset/stall bubble
    output [31:0] instruction_o
);

`include "opcode.vh"

reg  [31:0] immediate;
reg         illegal_inst;

// IF: NOP while the pipeline is in reset/stall, else the IMEM word
assign instruction_o = stall_read_i ? NOP : inst_mem_read_data;

// Exception (week 2 fix, Hasini): the course skeleton set `exception` here, in
// decode. But decode also sees the 2 wrong-path instructions after a taken
// branch, and those are squashed later. A program whose last instruction is
// "j ." fetches whatever follows it (zeros = illegal) and raised a false
// exception. Now the flag travels down ID/EX as illegal_inst_w and pipeline.v
// raises the exception only if the instruction is not squashed in EX.
wire bad_fetch = (inst_mem_offset != 2'b00);       // misaligned PC (jalr to odd address)

// Week 3: NeuroRV decode. Our three opcodes (custom-0, custom-1, SYSTEM) are
// not in the base case statement below, so the base decoder would call them
// illegal. Instead neurorv_decode decides: a known encoding sets one flag, a
// reserved one sets nv_illegal (docs/isa.md section 5).
wire nv_dot4, nv_rqrelu, nv_relu, nv_argmax, nv_lp_setup, nv_csr_read, nv_illegal, nv_reads_rd;
neurorv_decode u_nv_dec (
    .instr(instruction_i),
    .dot4(nv_dot4), .rqrelu(nv_rqrelu), .relu(nv_relu), .argmax(nv_argmax),
    .lp_setup(nv_lp_setup), .csr_read(nv_csr_read),
    .illegal(nv_illegal), .reads_rd(nv_reads_rd)
);
wire is_nv_opcode = (instruction_i[`OPCODE] == 7'b0001011) ||    // custom-0
                    (instruction_i[`OPCODE] == 7'b0101011) ||    // custom-1
                    (instruction_i[`OPCODE] == 7'b1110011);      // SYSTEM (csrrs)

always @(*) begin
    immediate    = 32'h0;
    illegal_inst = 1'b0;
    case (instruction_i[`OPCODE])
        JALR  : immediate = {{20{instruction_i[31]}}, instruction_i[31:20]};
        BRANCH: immediate = {{19{instruction_i[31]}}, instruction_i[31], instruction_i[7],
                             instruction_i[30:25], instruction_i[11:8], 1'b0};
        LOAD  : immediate = {{20{instruction_i[31]}}, instruction_i[31:20]};
        STORE : immediate = {{20{instruction_i[31]}}, instruction_i[31:25], instruction_i[11:7]};
        ARITHI: immediate = (instruction_i[`FUNC3] == SLL || instruction_i[`FUNC3] == SR)
                            ? {27'h0, instruction_i[24:20]}
                            : {{20{instruction_i[31]}}, instruction_i[31:20]};
        ARITHR: immediate = 32'h0;
        LUI   : immediate = {instruction_i[31:12], 12'h0};
        JAL   : immediate = {{11{instruction_i[31]}}, instruction_i[31], instruction_i[19:12],
                             instruction_i[20], instruction_i[30:21], 1'b0};
        // week 3 (H2): csrrs carries its CSR number to EX in the immediate
        7'b1110011: begin
                    immediate    = {20'h0, instruction_i[31:20]};
                    illegal_inst = nv_illegal;
                end
        default: illegal_inst = is_nv_opcode ? nv_illegal : 1'b1;
    endcase
end

id_ex_reg u_id_ex (
    .clk            (clk),
    .reset_n        (reset),
    .stall_n        (stall_read_i || ex_busy_i),   // D1: the instruction waits in decode
    .immediate_i    (immediate),
    .immediate_sel_i((instruction_i[`OPCODE] == JALR) || (instruction_i[`OPCODE] == LOAD) ||
                     (instruction_i[`OPCODE] == ARITHI)),
    .alu_i          ((instruction_i[`OPCODE] == ARITHI) || (instruction_i[`OPCODE] == ARITHR)),
    .lui_i          (instruction_i[`OPCODE] == LUI),
    .jal_i          (instruction_i[`OPCODE] == JAL),
    .jalr_i         (instruction_i[`OPCODE] == JALR),
    .branch_i       (instruction_i[`OPCODE] == BRANCH),
    .mem_write_i    (instruction_i[`OPCODE] == STORE),
    .mem_to_reg_i   (instruction_i[`OPCODE] == LOAD),
    .arithsubtype_i (instruction_i[`SUBTYPE] &&
                     !(instruction_i[`OPCODE] == ARITHI && instruction_i[`FUNC3] == ADD)),
    .pc_i           (inst_fetch_pc),
    .src1_sel_i     (instruction_i[`RS1]),
    .src2_sel_i     (instruction_i[`RS2]),
    .dest_reg_sel_i (instruction_i[`RD]),
    .alu_op_i       (instruction_i[`FUNC3]),
    .illegal_inst_i (illegal_inst || bad_fetch),
    .dot4_i         (nv_dot4),
    .rqrelu_i       (nv_rqrelu),
    .relu_i         (nv_relu),
    .argmax_i       (nv_argmax),
    .lp_setup_i     (nv_lp_setup),
    .csr_read_i     (nv_csr_read),
    .valid_i        (1'b1),          // only latched when stall_read is 0 (a real word)

    .execute_immediate_o (execute_immediate_w),
    .immediate_sel_o     (immediate_sel_w),
    .alu_o               (alu_w),
    .lui_o               (lui_w),
    .jal_o               (jal_w),
    .jalr_o              (jalr_w),
    .branch_o            (branch_w),
    .mem_write_o         (mem_write_w),
    .mem_to_reg_o        (mem_to_reg_w),
    .arithsubtype_o      (arithsubtype_w),
    .pc_o                (pc_w),
    .src1_sel_o          (src1_select_w),
    .src2_sel_o          (src2_select_w),
    .dest_reg_sel_o      (dest_reg_sel_w),
    .alu_op_o            (alu_operation_w),
    .illegal_inst_o      (illegal_inst_w),
    .dot4_o              (dot4_w),
    .rqrelu_o            (rqrelu_w),
    .relu_o              (relu_w),
    .argmax_o            (argmax_w),
    .lp_setup_o          (lp_setup_w),
    .csr_read_o          (csr_read_w),
    .valid_o             (valid_w)
);
endmodule

module id_ex_reg (
    input         clk,
    input         reset_n,
    input         stall_n,       // course naming: 1 = hold
    input  [31:0] immediate_i,
    input         immediate_sel_i,
    input         alu_i,
    input         lui_i,
    input         jal_i,
    input         jalr_i,
    input         branch_i,
    input         mem_write_i,
    input         mem_to_reg_i,
    input         arithsubtype_i,
    input  [31:0] pc_i,
    input  [4:0]  src1_sel_i,
    input  [4:0]  src2_sel_i,
    input  [4:0]  dest_reg_sel_i,
    input  [2:0]  alu_op_i,
    input         illegal_inst_i,
    input         dot4_i,
    input         rqrelu_i,
    input         relu_i,
    input         argmax_i,
    input         lp_setup_i,
    input         csr_read_i,
    input         valid_i,
    output reg [31:0] execute_immediate_o,
    output reg        immediate_sel_o,
    output reg        alu_o,
    output reg        lui_o,
    output reg        jal_o,
    output reg        jalr_o,
    output reg        branch_o,
    output reg        mem_write_o,
    output reg        mem_to_reg_o,
    output reg        arithsubtype_o,
    output reg [31:0] pc_o,
    output reg [4:0]  src1_sel_o,
    output reg [4:0]  src2_sel_o,
    output reg [4:0]  dest_reg_sel_o,
    output reg [2:0]  alu_op_o,
    output reg        illegal_inst_o,
    output reg        dot4_o,
    output reg        rqrelu_o,
    output reg        relu_o,
    output reg        argmax_o,
    output reg        lp_setup_o,
    output reg        csr_read_o,
    output reg        valid_o
);
always @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        execute_immediate_o <= 32'h0;  immediate_sel_o <= 1'b0;  alu_o <= 1'b0;
        lui_o <= 1'b0;  jal_o <= 1'b0;  jalr_o <= 1'b0;  branch_o <= 1'b0;
        mem_write_o <= 1'b0;  mem_to_reg_o <= 1'b0;  arithsubtype_o <= 1'b0;
        pc_o <= 32'h0;  src1_sel_o <= 5'h0;  src2_sel_o <= 5'h0;  dest_reg_sel_o <= 5'h0;
        alu_op_o <= 3'h0;  illegal_inst_o <= 1'b0;
        dot4_o <= 1'b0;  rqrelu_o <= 1'b0;  relu_o <= 1'b0;  argmax_o <= 1'b0;
        lp_setup_o <= 1'b0;  csr_read_o <= 1'b0;  valid_o <= 1'b0;   // reset = bubble
    end
    else if (!stall_n) begin
        execute_immediate_o <= immediate_i;      immediate_sel_o <= immediate_sel_i;
        alu_o <= alu_i;  lui_o <= lui_i;  jal_o <= jal_i;  jalr_o <= jalr_i;
        branch_o <= branch_i;  mem_write_o <= mem_write_i;  mem_to_reg_o <= mem_to_reg_i;
        arithsubtype_o <= arithsubtype_i;  pc_o <= pc_i;
        src1_sel_o <= src1_sel_i;  src2_sel_o <= src2_sel_i;  dest_reg_sel_o <= dest_reg_sel_i;
        alu_op_o <= alu_op_i;  illegal_inst_o <= illegal_inst_i;
        dot4_o <= dot4_i;  rqrelu_o <= rqrelu_i;  relu_o <= relu_i;  argmax_o <= argmax_i;
        lp_setup_o <= lp_setup_i;  csr_read_o <= csr_read_i;  valid_o <= valid_i;
    end
end
endmodule
