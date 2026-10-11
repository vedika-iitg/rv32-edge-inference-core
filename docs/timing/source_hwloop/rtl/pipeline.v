// Course skeleton pipeline.v (module pipe) with the TODOs filled in, plus
// [NeuroRV] lines: third register read port (dot4 accumulator) with the same
// WB bypass as ports 1 and 2, and the ex_busy hold for the 2-cycle rqrelu.
// Memory ports are brought out so a testbench can attach instr_mem/data_mem.
// Reference model used ONLY to generate the Section 2 timing diagram.
`include "IF_ID.v"
`include "execute.v"
`include "wb.v"
`include "hw_loop_unit.v"

module pipe
#(
    parameter [31:0] RESET = 32'h0000_0000
)
(
    input               clk,
    input               reset,
    input               stall,
    output              exception,
    output [31:0]       pc_out,

    input               inst_mem_is_valid,
    input       [31: 0] inst_mem_read_data,
    output      [31: 0] inst_mem_address,
    output              inst_mem_en,              // [NeuroRV] IMEM read enable
    input       [31: 0] dmem_read_data_temp,
    input               dmem_write_valid,
    input               dmem_read_valid,
    output              dmem_read_ready,
    output      [31: 0] dmem_read_address,
    output              dmem_write_ready,
    output      [31: 0] dmem_write_address,
    output      [31: 0] dmem_write_data,
    output      [ 3: 0] dmem_write_byte
);

    wire      [31: 0] dmem_read_data;
    wire      [ 1: 0] dmem_read_offset;
    wire              inst_mem_is_ready;

    wire               immediate_sel;
    wire       [ 4: 0] src1_select;
    wire       [ 4: 0] src2_select;
    wire       [ 4: 0] dest_reg_sel;
    wire       [ 2: 0] alu_operation;
    wire               arithsubtype;
    wire               mem_write;
    wire               mem_to_reg;
    wire               illegal_inst;
    wire       [31: 0] execute_immediate;
    wire               alu, lui, jal, jalr, branch;
    wire               dot4, rqrelu;              // [NeuroRV]
    wire               lpsetup;                   // [NeuroRV-HWLOOP]
    reg                stall_read;
    wire      [31: 0] instruction;
    wire      [31: 0] reg_rdata1, reg_rdata2, reg_rdata3;
    reg       [31: 0] regs [31: 1];

    wire        [31: 0] pc;
    wire        [31: 0] inst_fetch_pc;
    reg         [31: 0] fetch_pc;

    wire    wb_stall_first, wb_stall_second, wb_stall;

    wire         [31: 0] next_pc;
    wire         [31: 0] write_address;
    wire                 branch_taken;
    wire                 branch_stall;
    wire                 ex_busy;                 // [NeuroRV]
    wire                 rq_phase;
    wire         [31:0]  alu_operand1, alu_operand2;

    wire                wb_alu_to_reg;
    wire        [31: 0] wb_result;
    wire        [ 2: 0] wb_alu_operation;
    wire                wb_mem_write;
    wire                wb_mem_to_reg;
    wire        [ 4: 0] wb_dest_reg_sel;
    wire                wb_branch;
    wire                wb_branch_nxt;
    wire        [31: 0] wb_write_address;
    wire        [ 1: 0] wb_read_address;
    wire        [ 3: 0] wb_write_byte;
    wire        [31: 0] wb_write_data;
    wire        [31: 0] wb_read_data;

assign dmem_write_address = wb_write_address;
assign dmem_read_address  = alu_operand1 + execute_immediate;   // computed in EX
assign dmem_read_offset   = dmem_read_address[1:0];
assign dmem_read_ready    = mem_to_reg;
assign dmem_write_ready   = wb_mem_write;
assign dmem_write_data    = wb_write_data;
assign dmem_write_byte    = wb_write_byte;
assign dmem_read_data     = dmem_read_data_temp;
assign inst_mem_en        = !ex_busy;                           // [NeuroRV]

IF_ID IF_ID_stage (
    .clk(clk), .reset(reset), .stall(stall), .exception(exception),
    .inst_mem_is_valid(inst_mem_is_valid), .inst_mem_read_data(inst_mem_read_data),
    .stall_read_i(stall_read), .ex_busy_i(ex_busy),
    .inst_fetch_pc(inst_fetch_pc), .instruction_i(instruction),
    .wb_stall(wb_stall), .wb_alu_to_reg(wb_alu_to_reg), .wb_mem_to_reg(wb_mem_to_reg),
    .wb_dest_reg_sel(wb_dest_reg_sel), .wb_result(wb_result), .wb_read_data(wb_read_data),
    .inst_mem_offset(inst_mem_address[1:0]),
    .execute_immediate_w(execute_immediate), .immediate_sel_w(immediate_sel),
    .alu_w(alu), .lui_w(lui), .jal_w(jal), .jalr_w(jalr), .branch_w(branch),
    .mem_write_w(mem_write), .mem_to_reg_w(mem_to_reg), .arithsubtype_w(arithsubtype),
    .pc_w(pc), .src1_select_w(src1_select), .src2_select_w(src2_select),
    .dest_reg_sel_w(dest_reg_sel), .alu_operation_w(alu_operation),
    .illegal_inst_w(illegal_inst), .dot4_w(dot4), .rqrelu_w(rqrelu), .lpsetup_w(lpsetup),
    .instruction_o(instruction)
);

// Register read happens in EX (selects come from the ID/EX register), with a
// bypass from the instruction currently in WB. This is the only forwarding path.
wire wb_fwd_ok = !wb_stall && wb_alu_to_reg;
wire [31:0] wb_value = wb_mem_to_reg ? wb_read_data : wb_result;

assign reg_rdata1 = (src1_select == 5'd0) ? 32'h0 :
                    (wb_fwd_ok && wb_dest_reg_sel == src1_select) ? wb_value : regs[src1_select];
assign reg_rdata2 = (src2_select == 5'd0) ? 32'h0 :
                    (wb_fwd_ok && wb_dest_reg_sel == src2_select) ? wb_value : regs[src2_select];
// [NeuroRV] port 3, addressed by the rd field held in ID/EX
assign reg_rdata3 = (dest_reg_sel == 5'd0) ? 32'h0 :
                    (wb_fwd_ok && wb_dest_reg_sel == dest_reg_sel) ? wb_value : regs[dest_reg_sel];

integer i;
always @(posedge clk or negedge reset) begin
    if (!reset) begin
        for (i = 1; i < 32; i = i + 1)
            regs[i] <= 32'h0;
    end
    else if (wb_alu_to_reg && !stall_read && !wb_stall && wb_dest_reg_sel != 5'd0) begin
        regs[wb_dest_reg_sel] <= wb_mem_to_reg ? wb_read_data : wb_result;
    end
end

always @(posedge clk or negedge reset) begin
    if (!reset) stall_read <= 1'b1;
    else        stall_read <= stall;
end

execute execute (
    .clk(clk), .reset(reset),
    .reg_rdata1(reg_rdata1), .reg_rdata2(reg_rdata2), .reg_rdata3(reg_rdata3),
    .execute_imm(execute_immediate), .pc(pc), .fetch_pc(fetch_pc),
    .immediate_sel(immediate_sel), .mem_write(mem_write), .jal(jal), .jalr(jalr),
    .lui(lui), .alu(alu), .branch(branch), .arithsubtype(arithsubtype),
    .mem_to_reg(mem_to_reg), .stall_read(stall_read), .dot4(dot4), .rqrelu(rqrelu),
    .dest_reg_sel(dest_reg_sel), .alu_op(alu_operation), .dmem_raddr(dmem_read_offset),
    .wb_branch_i(wb_branch), .wb_branch_nxt_i(wb_branch_nxt),
    .alu_operand1(alu_operand1), .alu_operand2(alu_operand2),
    .write_address(write_address), .branch_stall(branch_stall),
    .next_pc(next_pc), .branch_taken(branch_taken),
    .ex_busy(ex_busy), .rq_phase_o(rq_phase),
    .wb_result(wb_result), .wb_mem_write(wb_mem_write), .wb_alu_to_reg(wb_alu_to_reg),
    .wb_dest_reg_sel(wb_dest_reg_sel), .wb_branch(wb_branch), .wb_branch_nxt(wb_branch_nxt),
    .wb_mem_to_reg(wb_mem_to_reg), .wb_read_address(wb_read_address),
    .mem_alu_operation(wb_alu_operation)
);

// PC update. [NeuroRV] also holds while EX is busy.
// [NeuroRV-HWLOOP] hardware loop unit (reference version of rtl/hw_loop_unit.v
// with the Milestone 3 TODOs filled in). lp.setup is in EX: rs1 = count,
// rs2 = address of the last body instruction, pc = PC of the lp.setup.
wire        fetch_advance = !stall_read && !ex_busy;
wire        ex_redirect   = !branch_stall && (next_pc != fetch_pc + 4);   // taken branch/jump in EX
wire        loop_jump, loop_active;
wire [31:0] loop_target, loop_count;
hw_loop_unit u_hwloop (
    .clk(clk), .reset_n(reset),
    .setup_valid(lpsetup && !branch_stall && !stall_read),
    .setup_count(reg_rdata1), .setup_end(reg_rdata2), .setup_pc(pc),
    .fetch_pc(fetch_pc), .fetch_advance(fetch_advance), .branch_taken(ex_redirect),
    .loop_jump(loop_jump), .loop_target(loop_target), .loop_active(loop_active),
    .loop_count_o(loop_count)
);

always @(posedge clk or negedge reset) begin
    if (!reset)
        fetch_pc <= RESET;
    else if (!stall_read && !ex_busy)
        fetch_pc <= branch_stall ? fetch_pc + 4 :
                    ex_redirect  ? next_pc :
                    loop_jump    ? loop_target :      // [NeuroRV-HWLOOP]
                                   next_pc;
end

wb wb_stage (
    .clk(clk), .reset(reset),
    .stall_read_i(stall_read), .ex_busy_i(ex_busy), .fetch_pc_i(fetch_pc),
    .wb_branch_i(wb_branch), .wb_mem_to_reg_i(wb_mem_to_reg),
    .mem_write_i(mem_write), .write_address_i(write_address),
    .alu_operand2_i(alu_operand2), .alu_operation_i(alu_operation),
    .wb_alu_operation_i(wb_alu_operation), .wb_read_address_i(wb_read_address),
    .dmem_read_data_i(dmem_read_data), .dmem_write_valid_i(dmem_write_valid),
    .inst_mem_address_o(inst_mem_address), .inst_mem_is_ready_o(inst_mem_is_ready),
    .wb_stall_o(wb_stall), .wb_write_address_o(wb_write_address),
    .wb_write_data_o(wb_write_data), .wb_write_byte_o(wb_write_byte),
    .wb_read_data_o(wb_read_data), .inst_fetch_pc_o(inst_fetch_pc),
    .wb_stall_first_o(wb_stall_first), .wb_stall_second_o(wb_stall_second)
);

// ---- debug only (not hardware): PC of the instruction in WB, for the trace
reg [31:0] dbg_wb_pc;
reg        dbg_wb_bubble;
always @(posedge clk or negedge reset) begin
    if (!reset) begin dbg_wb_pc <= 32'hFFFF_FFFF; dbg_wb_bubble <= 1'b1; end
    else if (!stall_read) begin dbg_wb_pc <= pc; dbg_wb_bubble <= ex_busy; end
end

assign pc_out = fetch_pc;

endmodule
