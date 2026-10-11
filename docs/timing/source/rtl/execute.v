`timescale 1ns/1ps
// Course skeleton execute.v with the TODOs filled in, plus [NeuroRV] lines:
//   - dot4: one EX cycle, accumulator = third register read port (reg_rdata3)
//   - rqrelu: TWO EX cycles (E1 = 32x32 multiply into rq_prod, E2 = >>>24 and
//     clamp to 0..127). In E1, ex_busy = 1 freezes PC, IMEM output, IF/ID and
//     ID/EX, and a bubble goes into EX/WB.
// Reference model used ONLY to generate the Section 2 timing diagram.
module execute
#(
    parameter [31:0] RESET = 32'h0000_0000
)
(
    input clk,
    input reset,
    input  [31:0] reg_rdata1,
    input  [31:0] reg_rdata2,
    input  [31:0] reg_rdata3,          // [NeuroRV] old rd (dot4 accumulator)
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
    input         dot4,                // [NeuroRV]
    input         rqrelu,              // [NeuroRV]
    input  [4:0]  dest_reg_sel,
    input  [2:0]  alu_op,
    input  [1:0]  dmem_raddr,
    input         wb_branch_i,
    input         wb_branch_nxt_i,
    output [31:0] alu_operand1,
    output [31:0] alu_operand2,
    output [31:0] write_address,
    output        branch_stall,
    output reg [31:0] next_pc,
    output reg    branch_taken,
    output        ex_busy,             // [NeuroRV]
    output        rq_phase_o,          // [NeuroRV] debug: 1 in E2 of rqrelu
    output [31:0] wb_result,
    output        wb_mem_write,
    output        wb_alu_to_reg,
    output [4:0]  wb_dest_reg_sel,
    output        wb_branch,
    output        wb_branch_nxt,
    output        wb_mem_to_reg,
    output [1:0]  wb_read_address,
    output [2:0]  mem_alu_operation
);

`include "opcode.vh"

reg  [31:0] ex_result;
wire [32:0] ex_result_subs;
wire [32:0] ex_result_subu;

assign alu_operand1 = reg_rdata1;
assign alu_operand2 = immediate_sel ? execute_imm : reg_rdata2;

assign ex_result_subs = {alu_operand1[31], alu_operand1} - {alu_operand2[31], alu_operand2};
assign ex_result_subu = {1'b0, alu_operand1} - {1'b0, alu_operand2};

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

// ---------------------------------------------------------------- [NeuroRV]
// DOT4: rd = rd + sum(int8(rs1[i]) * int8(rs2[i]))  (same as rtl/dot4_unit.v)
wire [31:0] dot4_result;
dot4_unit u_dot4 (.a(alu_operand1), .b(alu_operand2), .acc(reg_rdata3), .result(dot4_result));

// RQRELU: 2 EX cycles. A squashed rqrelu (in a branch shadow) never stalls.
reg               rq_phase;            // 0 = E1 (multiply), 1 = E2 (shift/clamp)
reg signed [63:0] rq_prod;
assign ex_busy    = rqrelu && !rq_phase && !branch_stall;
assign rq_phase_o = rq_phase;

always @(posedge clk or negedge reset) begin
    if (!reset)          rq_phase <= 1'b0;
    else if (!stall_read) rq_phase <= ex_busy;
end
always @(posedge clk)
    if (ex_busy) rq_prod <= $signed(alu_operand1) * $signed(alu_operand2);

wire signed [63:0] rq_shifted = rq_prod >>> 24;
wire [31:0] rq_result = (rq_shifted < 0)   ? 32'd0   :
                        (rq_shifted > 127) ? 32'd127 : rq_shifted[31:0];
// -------------------------------------------------------------------------

always @(*) begin
    case (1'b1)
        mem_write: ex_result = alu_operand2;
        jal, jalr: ex_result = pc + 4;
        lui:       ex_result = execute_imm;
        dot4:      ex_result = dot4_result;        // [NeuroRV]
        rqrelu:    ex_result = rq_result;          // [NeuroRV] valid in E2
        alu: begin
            case (alu_op)
                ADD : ex_result = arithsubtype ? alu_operand1 - alu_operand2
                                               : alu_operand1 + alu_operand2;
                SLL : ex_result = alu_operand1 << alu_operand2[4:0];
                SLT : ex_result = ex_result_subs[32];
                SLTU: ex_result = ex_result_subu[32];
                XOR : ex_result = alu_operand1 ^ alu_operand2;
                SR  : ex_result = arithsubtype ? $signed(alu_operand1) >>> alu_operand2[4:0]
                                               : alu_operand1 >> alu_operand2[4:0];
                OR  : ex_result = alu_operand1 | alu_operand2;
                AND : ex_result = alu_operand1 & alu_operand2;
                default: ex_result = 'hx;
            endcase
        end
        default: ex_result = 'hx;
    endcase
end

ex_mem_wb_reg u_ex_mem_wb (
    .clk           (clk),
    .reset_n       (reset),
    .stall_n       (stall_read),
    .ex_result     (ex_result),
    .mem_write     (mem_write && !branch_stall && !ex_busy),
    .alu_to_reg    ((alu | lui | jal | jalr | mem_to_reg | dot4 | rqrelu) && !ex_busy),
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
