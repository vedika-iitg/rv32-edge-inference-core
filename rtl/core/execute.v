`timescale 1ns/1ps
// =============================================================================
// execute.v - stage 2 of the course core (Lab 3 skeleton, TODOs filled in):
// operand mux, ALU, branch compare and next PC, the EX/WB pipeline register.
// Branches and jumps resolve HERE, so a taken one costs 2 flushed slots
// (branch_stall = wb_branch || wb_branch_nxt squashes the next two instructions).
// Week 3: the NeuroRV results join the result mux here: counter reads (H2),
// dot4 (V1), rqrelu / relu / argmax (B9).
// =============================================================================
module execute
#(
    parameter [31:0] RESET = 32'h0000_0000
)
(
    input clk,
    input reset,
    input  [31:0] reg_rdata1,
    input  [31:0] reg_rdata2,
    input  [31:0] reg_rdata3,         // week 3: old rd (third read port), dot4 accumulator
    input         dot4,               // week 3: dot4 rd, rs1, rs2 in EX
    input         rqrelu,             // week 3 (B9): rqrelu rd, rs1, rs2 (2 EX cycles)
    input         relu,               //              relu rd, rs1
    input         argmax,             //              argmax rd, rs1, rs2 (uses old rd)
    input  [31:0] execute_imm,
    input  [31:0] pc,
    input  [31:0] fetch_pc,
    input         immediate_sel,
    input         mem_write,
    input         jal,
    input         jalr,
    input         lui,
    input         alu,
    input         branch,
    input         arithsubtype,
    input         mem_to_reg,
    input         stall_read,
    input  [4:0]  dest_reg_sel,
    input  [2:0]  alu_op,
    input  [1:0]  dmem_raddr,
    input         csr_read,           // week 3: csrrs rd, cycle/instret/hpm3, x0
    input  [31:0] csr_rdata,          //   counter value from perf_counters
    input         wb_branch_i,
    input         wb_branch_nxt_i,
    output [31:0] alu_operand1,
    output [31:0] alu_operand2,
    output [31:0] write_address,
    output        branch_stall,
    output reg [31:0] next_pc,
    output reg    branch_taken,
    output [31:0] wb_result,
    output        wb_mem_write,
    output        wb_alu_to_reg,
    output [4:0]  wb_dest_reg_sel,
    output        wb_branch,
    output        wb_branch_nxt,
    output        wb_mem_to_reg,
    output [1:0]  wb_read_address,
    output [2:0]  mem_alu_operation,
    output        ex_busy             // week 3 (D1): EX needs one more cycle (rqrelu E1)
);

`include "opcode.vh"

reg  [31:0] ex_result;
wire [32:0] ex_result_subs;
wire [32:0] ex_result_subu;

assign alu_operand1 = reg_rdata1;
assign alu_operand2 = immediate_sel ? execute_imm : reg_rdata2;

assign ex_result_subs = {alu_operand1[31], alu_operand1} - {alu_operand2[31], alu_operand2};
assign ex_result_subu = {1'b0, alu_operand1} - {1'b0, alu_operand2};

// SRA/SRAI (week 2 fix): written as its own signed wire. Inside
// "cond ? $signed(a) >>> n : a >> n" the unsigned branch makes the WHOLE
// expression unsigned, and Verilog then does >>> as a LOGICAL shift, so
// srai x, 0x84000000, 24 gave 0x00000084 instead of 0xFFFFFF84. Found by
// sw/tests/memtest.c (gcc sign-extends a char with slli + srai).
wire signed [31:0] ex_result_sra = $signed(alu_operand1) >>> alu_operand2[4:0];

// Week 3 (V1): DOT4, rd = rd + 4 signed int8 products (rtl/dot4_unit.v).
// One EX cycle, no stall: the 4 multiplies run in parallel on DSP48 slices.
// a = rs1 (alu_operand1), b = rs2 (alu_operand2: custom instructions never
// select the immediate), acc = old rd from the third read port, so a chain of
// dot4 into the same rd gets each new sum through the WB bypass.
wire [31:0] dot4_result;
dot4_unit u_dot4 (.a(alu_operand1), .b(alu_operand2), .acc(reg_rdata3), .result(dot4_result));

wire [31:0] rq_result, relu_result, argmax_result;

assign write_address = alu_operand1 + execute_imm;
assign branch_stall  = wb_branch_nxt_i || wb_branch_i;

always @(*) begin
    next_pc      = fetch_pc + 4;
    branch_taken = !branch_stall;
    case (1'b1)
        jal  : next_pc = pc + execute_imm;
        jalr : next_pc = alu_operand1 + execute_imm;
        branch: begin
            case (alu_op)
                BEQ:  begin next_pc = (ex_result_subs == 0) ? pc + execute_imm : fetch_pc + 4;
                            if (ex_result_subs != 0) branch_taken = 1'b0; end
                BNE:  begin next_pc = (ex_result_subs != 0) ? pc + execute_imm : fetch_pc + 4;
                            if (ex_result_subs == 0) branch_taken = 1'b0; end
                BLT:  begin next_pc = ex_result_subs[32] ? pc + execute_imm : fetch_pc + 4;
                            if (!ex_result_subs[32]) branch_taken = 1'b0; end
                BGE:  begin next_pc = !ex_result_subs[32] ? pc + execute_imm : fetch_pc + 4;
                            if (ex_result_subs[32]) branch_taken = 1'b0; end
                BLTU: begin next_pc = ex_result_subu[32] ? pc + execute_imm : fetch_pc + 4;
                            if (!ex_result_subu[32]) branch_taken = 1'b0; end
                BGEU: begin next_pc = !ex_result_subu[32] ? pc + execute_imm : fetch_pc + 4;
                            if (ex_result_subu[32]) branch_taken = 1'b0; end
                default: next_pc = fetch_pc;
            endcase
        end
        default: begin
            next_pc      = fetch_pc + 4;
            branch_taken = 1'b0;
        end
    endcase
end

always @(*) begin
    case (1'b1)
        mem_write: ex_result = alu_operand2;
        jal, jalr: ex_result = pc + 4;
        lui:       ex_result = execute_imm;
        csr_read:  ex_result = csr_rdata;
        dot4:      ex_result = dot4_result;
        rqrelu:    ex_result = rq_result;         // valid in E2
        relu:      ex_result = relu_result;
        argmax:    ex_result = argmax_result;
        alu: begin
            case (alu_op)
                ADD : ex_result = arithsubtype ? alu_operand1 - alu_operand2
                                               : alu_operand1 + alu_operand2;
                SLL : ex_result = alu_operand1 << alu_operand2[4:0];
                SLT : ex_result = ex_result_subs[32];
                SLTU: ex_result = ex_result_subu[32];
                XOR : ex_result = alu_operand1 ^ alu_operand2;
                SR  : ex_result = arithsubtype ? ex_result_sra
                                               : alu_operand1 >> alu_operand2[4:0];
                OR  : ex_result = alu_operand1 | alu_operand2;
                AND : ex_result = alu_operand1 & alu_operand2;
                default: ex_result = 'hx;
            endcase
        end
        default: ex_result = 'hx;
    endcase
end

// Week 3 (D1): ex_busy = 1 while a 2-cycle instruction is in its FIRST EX
// cycle. Then fetch, the IMEM output and ID/EX hold still (pipeline.v,
// IF_ID.v, wb.v), and a bubble goes into EX/WB below, so nothing is written
// or redirected twice. Only rqrelu needs it.
//
// Week 3 (B9): rqrelu takes 2 EX cycles (rtl/requant_relu.v):
//   E1  rq_phase = 0, ex_busy = 1: the 32 x 16 product is captured at the edge
//   E2  rq_phase = 1, ex_busy = 0: shift + clamp, the result goes to EX/WB
// An rqrelu in the shadow of a taken branch is squashed, so it never stalls.
reg rq_phase;
assign ex_busy = rqrelu && !rq_phase && !branch_stall;
always @(posedge clk or negedge reset) begin
    if (!reset)           rq_phase <= 1'b0;
    else if (!stall_read) rq_phase <= ex_busy;
end

requant_relu u_rq   (.clk(clk), .start(ex_busy), .acc(alu_operand1), .mult(alu_operand2),
                     .result(rq_result));
relu_unit    u_relu (.x(alu_operand1), .y(relu_result));
// argmax: cur = old rd (third read port), score = rs1, index = rs2
argmax_unit  u_am   (.cur(reg_rdata3), .score(alu_operand1), .idx(alu_operand2),
                     .next(argmax_result));

ex_mem_wb_reg u_ex_mem_wb (
    .clk           (clk),
    .reset_n       (reset),
    .stall_n       (stall_read),
    .ex_result     (ex_result),
    .mem_write     (mem_write && !branch_stall && !ex_busy),
    .alu_to_reg    ((alu | lui | jal | jalr | mem_to_reg | csr_read | dot4 |
                       rqrelu | relu | argmax) && !ex_busy),
    .dest_reg_sel  (dest_reg_sel),
    .branch_taken  (branch_taken && !ex_busy),
    .mem_to_reg    (mem_to_reg && !ex_busy),
    .read_address  (dmem_raddr),
    .alu_operation (alu_op),
    .ex_mem_result        (wb_result),
    .ex_mem_mem_write     (wb_mem_write),
    .ex_mem_alu_to_reg    (wb_alu_to_reg),
    .ex_mem_dest_reg_sel  (wb_dest_reg_sel),
    .ex_mem_branch        (wb_branch),
    .ex_mem_branch_nxt    (wb_branch_nxt),
    .ex_mem_mem_to_reg    (wb_mem_to_reg),
    .ex_mem_read_address  (wb_read_address),
    .ex_mem_alu_operation (mem_alu_operation)
);
endmodule

module ex_mem_wb_reg (
    input         clk,
    input         reset_n,
    input         stall_n,
    input  [31:0] ex_result,
    input         mem_write,
    input         alu_to_reg,
    input  [4:0]  dest_reg_sel,
    input         branch_taken,
    input         mem_to_reg,
    input  [1:0]  read_address,
    input  [2:0]  alu_operation,
    output reg [31:0] ex_mem_result,
    output reg        ex_mem_mem_write,
    output reg        ex_mem_alu_to_reg,
    output reg [4:0]  ex_mem_dest_reg_sel,
    output reg        ex_mem_branch,
    output reg        ex_mem_branch_nxt,
    output reg        ex_mem_mem_to_reg,
    output reg [1:0]  ex_mem_read_address,
    output reg [2:0]  ex_mem_alu_operation
);
always @(posedge clk or negedge reset_n) begin
    if (!reset_n) begin
        ex_mem_result <= 32'h0;  ex_mem_mem_write <= 1'b0;  ex_mem_alu_to_reg <= 1'b0;
        ex_mem_dest_reg_sel <= 5'h0;  ex_mem_branch <= 1'b0;  ex_mem_branch_nxt <= 1'b0;
        ex_mem_mem_to_reg <= 1'b0;  ex_mem_read_address <= 2'h0;  ex_mem_alu_operation <= 3'h0;
    end
    else if (!stall_n) begin
        ex_mem_result        <= ex_result;
        ex_mem_mem_write     <= mem_write;
        ex_mem_alu_to_reg    <= alu_to_reg;
        ex_mem_dest_reg_sel  <= dest_reg_sel;
        ex_mem_branch        <= branch_taken;
        ex_mem_branch_nxt    <= ex_mem_branch;
        ex_mem_mem_to_reg    <= mem_to_reg;
        ex_mem_read_address  <= read_address;
        ex_mem_alu_operation <= alu_operation;
    end
end
endmodule
