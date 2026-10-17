`timescale 1ns/1ps

module pipe 
#(
    parameter [31:0] RESET = 32'h0000_0000
)
(
    input         clk,
    input         reset_n,
    input  [31:0] inst_mem_data_i,
    input  [31:0] dmem_read_data_i,
    input         dmem_write_valid_i,

    // Outputs to Memory & Peripherals
    output [31:0] inst_mem_address_o,
    output        inst_mem_is_ready_o,
    output [31:0] dmem_addr_o,
    output [31:0] dmem_write_data_o,
    output [3:0]  dmem_write_byte_o,
    output        dmem_write_en_o,
    
    // Peripheral IO pins
    output        uart_tx_pin,
    output [6:0]  seg_out,
    output [3:0]  anode_out
);

    // Internal pipeline wires
    wire [31:0] fetch_pc, current_pc;
    wire [31:0] wb_write_address, wb_write_data, wb_read_data;
    wire [31:0] alu_operand1, alu_operand2, write_address;
    wire [31:0] reg_rdata1, reg_rdata2, reg_rdata3;
    wire [31:0] execute_imm;
    wire [4:0]  dest_reg_sel, wb_dest_reg_sel;
    wire        branch_stall, branch_taken, next_pc_sel;
    wire [31:0] next_pc;

    // Custom and Control Wires
    wire        immediate_sel, mem_write, jal, jalr, lui, alu, branch, arithsubtype, mem_to_reg, stall_read;
    wire        dot4_enable, requant_enable, relu_enable, argmax_enable, custom_select, loop_setup;
    wire        loop_cfg_valid;
    wire [31:0] loop_cfg_data1, loop_cfg_data2;
    wire [31:0] wb_result;
    wire        wb_mem_write, wb_alu_to_reg, wb_branch, wb_branch_nxt, wb_mem_to_reg;
    wire [1:0]  wb_read_address;
    wire [2:0]  alu_op, mem_alu_operation;
    wire        loop_jump_valid;
    wire [31:0] loop_target_pc;

    // MMIO & Peripheral Wires
    wire        sel_sram, sel_neuro_cfg, sel_hw_loop, sel_uart, sel_7seg, decode_error;

    // 1. Hardware Loop Controller Instance
    hw_loop_unit u_hw_loop (
        .clk             (clk),
        .reset_n         (reset_n),
        .loop_cfg_valid  (loop_cfg_valid),
        .loop_cfg_data1  (loop_cfg_data1),
        .loop_cfg_data2  (loop_cfg_data2),
        .ex_pc           (fetch_pc), // or latched EX PC
        .current_pc      (fetch_pc),
        .loop_jump_valid (loop_jump_valid),
        .loop_target_pc  (loop_target_pc)
    );

    // 2. Fetch / Decode Stage (IF_ID)
    IF_ID u_if_id (
        .clk                  (clk),
        .reset                (reset_n),
        .instruction_i        (inst_mem_data_i),
        .fetch_pc_i           (fetch_pc),
        .next_pc_i            (loop_jump_valid ? loop_target_pc : next_pc),
        .branch_taken_i       (branch_taken || loop_jump_valid),
        .wb_stall_i           (branch_stall),
        
        // Decoded Outputs
        .reg_rdata1_o         (reg_rdata1),
        .reg_rdata2_o         (reg_rdata2),
        .reg_rdata3_o         (reg_rdata3),
        .execute_imm_o        (execute_imm),
        .pc_o                 (),
        .fetch_pc_o           (fetch_pc),
        .immediate_sel_o      (immediate_sel),
        .mem_write_o          (mem_write),
        .jal_o                (jal),
        .jalr_o               (jalr),
        .lui_o                (lui),
        .alu_o                (alu),
        .branch_o             (branch),
        .arithsubtype_o       (arithsubtype),
        .mem_to_reg_o         (mem_to_reg),
        .stall_read_o         (stall_read),
        .dot4_enable_o        (dot4_enable),
        .requant_enable_o     (requant_enable),
        .relu_enable_o        (relu_enable),
        .argmax_enable_o      (argmax_enable),
        .custom_select_o      (custom_select),
        .loop_setup_o         (loop_setup),
        .dest_reg_sel_o       (dest_reg_sel),
        .alu_op_o             (alu_op),
        .dmem_raddr_o         ()
    );

    // 3. Execute Stage (execute)
    execute u_execute (
        .clk              (clk),
        .reset            (reset_n),
        .reg_rdata1       (reg_rdata1),
        .reg_rdata2       (reg_rdata2),
        .reg_rdata3       (reg_rdata3),
        .execute_imm      (execute_imm),
        .pc               (fetch_pc),
        .fetch_pc         (fetch_pc),
        .immediate_sel    (immediate_sel),
        .mem_write        (mem_write),
        .jal              (jal),
        .jalr             (jalr),
        .lui              (lui),
        .alu              (alu),
        .branch           (branch),
        .arithsubtype     (arithsubtype),
        .mem_to_reg       (mem_to_reg),
        .stall_read       (stall_read),
        .dot4_enable      (dot4_enable),
        .requant_enable   (requant_enable),
        .relu_enable      (relu_enable),
        .custom_select    (custom_select),
        .loop_setup       (loop_setup),
        .dest_reg_sel     (dest_reg_sel),
        .alu_op           (alu_op),
        .dmem_raddr       (2'b00),
        .wb_branch_i      (wb_branch),
        .wb_branch_nxt_i  (wb_branch_nxt),
        .alu_operand1     (alu_operand1),
        .alu_operand2     (alu_operand2),
        .write_address    (write_address),
        .branch_stall     (branch_stall),
        .next_pc          (next_pc),
        .branch_taken     (branch_taken),
        .loop_cfg_valid   (loop_cfg_valid),
        .loop_cfg_data1   (loop_cfg_data1),
        .loop_cfg_data2   (loop_cfg_data2),
        .wb_result        (wb_result),
        .wb_mem_write     (wb_mem_write),
        .wb_alu_to_reg    (wb_alu_to_reg),
        .wb_dest_reg_sel  (wb_dest_reg_sel),
        .wb_branch        (wb_branch),
        .wb_branch_nxt    (wb_branch_nxt),
        .wb_mem_to_reg    (wb_mem_to_reg),
        .wb_read_address  (wb_read_address),
        .mem_alu_operation(mem_alu_operation)
    );

    // 4. Writeback & Memory Stage (wb)
    wb u_wb (
        .clk                 (clk),
        .reset               (reset_n),
        .stall_read_i        (stall_read),
        .fetch_pc_i          (fetch_pc),
        .wb_branch_i         (wb_branch),
        .wb_mem_to_reg_i     (wb_mem_to_reg),
        .mem_write_i         (wb_mem_write),
        .write_address_i     (write_address),
        .alu_operand2_i      (alu_operand2),
        .alu_operation_i     (mem_alu_operation),
        .wb_alu_operation_i  (mem_alu_operation),
        .wb_read_address_i   (wb_read_address),
        .dmem_read_data_i    (dmem_read_data_i),
        .dmem_write_valid_i  (dmem_write_valid_i),
        .inst_mem_address_o  (inst_mem_address_o),
        .inst_mem_is_ready_o (inst_mem_is_ready_o),
        .wb_stall_o          (),
        .wb_write_address_o  (dmem_addr_o),
        .wb_write_data_o     (dmem_write_data_o),
        .wb_write_byte_o     (dmem_write_byte_o),
        .wb_read_data_o      (wb_read_data),
        .inst_fetch_pc_o     (),
        .wb_stall_first_o    (),
        .wb_stall_second_o   ()
    );

    // 5. MMIO Address Decoder
    mmio_decoder u_mmio (
        .addr           (dmem_addr_o),
        .mem_req        (wb_mem_write),
        .sel_sram       (sel_sram),
        .sel_neuro_cfg  (sel_neuro_cfg),
        .sel_hw_loop    (sel_hw_loop),
        .sel_uart       (sel_uart),
        .sel_7seg       (sel_7seg),
        .decode_error   (decode_error)
    );

    // 6. Peripheral Instantiations
    uart_peripheral u_uart (
        .clk          (clk),
        .reset_n      (reset_n),
        .sel_uart     (sel_uart),
        .wr_en        (wb_mem_write),
        .wr_data      (dmem_write_data_o),
        .uart_tx_pin  (uart_tx_pin),
        .uart_ready   ()
    );

    seven_seg_peripheral u_7seg (
        .clk          (clk),
        .reset_n      (reset_n),
        .sel_7seg     (sel_7seg),
        .wr_en        (wb_mem_write),
        .wr_data      (dmem_write_data_o),
        .seg_out      (seg_out),
        .anode_out    (anode_out)
    );

    assign dmem_write_en_o = wb_mem_write && sel_sram;

endmodule