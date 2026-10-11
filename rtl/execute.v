`timescale 1ns/1ps

module execute
#(
    parameter [31:0] RESET = 32'h0000_0000
)
(
    input clk,
    input reset,

    input  [31:0] reg_rdata1,
    input  [31:0] reg_rdata2,
    input  [31:0] reg_rdata3,        // Accumulator for DOT4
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
    input         dot4_enable,
    input         requant_enable,
    input         relu_enable,
    input         custom_select,
    input         loop_setup,        // CUSTOM1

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
    output reg        branch_taken,

    output        loop_cfg_valid,
    output [31:0] loop_cfg_data1,
    output [31:0] loop_cfg_data2,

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
                    BEQ:  begin
                        next_pc = (ex_result_subs == 0) ? pc + execute_imm : fetch_pc + 4;
                        if (ex_result_subs != 0) branch_taken = 1'b0;
                    end
                    BNE:  begin
                        next_pc = (ex_result_subs != 0) ? pc + execute_imm : fetch_pc + 4;
                        if (ex_result_subs == 0) branch_taken = 1'b0;
                    end
                    BLT:  begin
                        next_pc = ex_result_subs[32] ? pc + execute_imm : fetch_pc + 4;
                        if (!ex_result_subs[32]) branch_taken = 1'b0;
                    end
                    BGE:  begin
                        next_pc = (!ex_result_subs[32]) ? pc + execute_imm : fetch_pc + 4;
                        if (ex_result_subs[32]) branch_taken = 1'b0;
                    end
                    BLTU: begin
                        next_pc = ex_result_subu[32] ? pc + execute_imm : fetch_pc + 4;
                        if (!ex_result_subu[32]) branch_taken = 1'b0;
                    end
                    BGEU: begin
                        next_pc = (!ex_result_subu[32]) ? pc + execute_imm : fetch_pc + 4;
                        if (ex_result_subu[32]) branch_taken = 1'b0;
                    end
                    default: next_pc = fetch_pc + 4;
                endcase
            end

            default: begin
                next_pc      = fetch_pc + 4;
                branch_taken = 1'b0;
            end
        endcase
    end

    // Custom Units Instances
    wire [31:0] dot4_result, rq_result, relu_result;

    dot4_unit u_dot4    (.a(reg_rdata1), .b(reg_rdata2), .acc(reg_rdata3), .result(dot4_result));
    requant_unit u_rq   (.acc(reg_rdata1), .mult(reg_rdata2), .result(rq_result));
    relu_unit u_relu    (.a(reg_rdata1), .result(relu_result));

    reg [31:0] custom_result;
    always @(*) begin
        custom_result = 32'h0;
        if      (dot4_enable)    custom_result = dot4_result;
        else if (requant_enable) custom_result = rq_result;
        else if (relu_enable)    custom_result = relu_result;
    end

    assign loop_cfg_valid = loop_setup && !branch_stall && !stall_read;
    assign loop_cfg_data1 = reg_rdata1;
    assign loop_cfg_data2 = reg_rdata2;

    always @(*) begin
        case (1'b1)
            custom_select: ex_result = custom_result;
            mem_write:     ex_result = alu_operand2;
            jal, jalr:     ex_result = pc + 4;
            lui:           ex_result = execute_imm;

            alu: begin
                case (alu_op)
                    ADD : ex_result = arithsubtype ? alu_operand1 - alu_operand2 : alu_operand1 + alu_operand2;
                    SLL : ex_result = alu_operand1 << alu_operand2[4:0];
                    SLT : ex_result = ex_result_subs[32];
                    SLTU: ex_result = ex_result_subu[32];
                    XOR : ex_result = alu_operand1 ^ alu_operand2;
                    SR  : ex_result = arithsubtype ? $signed(alu_operand1) >>> alu_operand2[4:0] : alu_operand1 >>> alu_operand2[4:0];
                    OR  : ex_result = alu_operand1 | alu_operand2;
                    AND : ex_result = alu_operand1 & alu_operand2;
                    default: ex_result = 'hx;
                endcase
            end
            default: ex_result = 'hx;
        endcase
    end

    ex_mem_wb_reg u_ex_mem_wb (
        .clk             (clk),
        .reset_n         (reset),
        .stall_n         (stall_read),
        .ex_result       (ex_result),
        .mem_write       (mem_write && !branch_stall),
        .alu_to_reg      (alu | lui | jal | jalr | mem_to_reg | custom_select),
        .dest_reg_sel    (dest_reg_sel),
        .branch_taken    (branch_taken),
        .mem_to_reg      (mem_to_reg),
        .read_address    (dmem_raddr),
        .alu_operation   (alu_op),
        .ex_mem_result   (wb_result),
        .ex_mem_mem_write(wb_mem_write),
        .ex_mem_alu_to_reg(wb_alu_to_reg),
        .ex_mem_dest_reg_sel(wb_dest_reg_sel),
        .ex_mem_branch   (wb_branch),
        .ex_mem_branch_nxt(wb_branch_nxt),
        .ex_mem_mem_to_reg(wb_mem_to_reg),
        .ex_mem_read_address(wb_read_address),
        .ex_mem_alu_operation(mem_alu_operation)
    );

endmodule