`timescale 1ns/1ps
// =============================================================================
// pipeline.v - module pipe: the course's 3-stage RV32I core (Lab 5 skeleton,
// TODOs filled in) = IF_ID -> execute -> wb, plus the register file.
//
//   stage 1  IF+ID   IF_ID.v    fetch, decode, ID/EX register
//   stage 2  EX      execute.v  register read, ALU, branch, EX/WB register
//   stage 3  MEM+WB  wb.v       store/load formatting, register write
//
// Week 2 changes (Vedika):
//   1. third register read port (reg_rdata3), addressed by the rd field in
//      ID/EX, with the same WB bypass as ports 1 and 2. dot4 and argmax read
//      the OLD value of rd (docs/isa.md), so they need it.
//   2. dmem_read_ready is gated with !branch_stall, so a load in the shadow
//      of a taken branch never reaches memory. Needed because reading UART
//      RXDATA has a side effect (it pops the received byte).
//   3. (Hasini) exception is raised here, in EX, and only for an instruction
//      that is not squashed; see the note in IF_ID.v.
//
// Week 3 (one commit per unit, in this order):
//   H1 Hasini     NeuroRV decoder in IF_ID; its flags come down ID/EX
//   H2 Hasini     performance counters + csrrs reads
//   V1 Vedika     DOT4 in EX (uses the third read port)
//   Y1 Yukta      hardware loop on the fetch PC
//   D1 Vidhathri  ex_busy: hold fetch and ID/EX while EX needs a 2nd cycle
//   B9 Bhuvana    rqrelu (2 cycles), relu, argmax in EX
// =============================================================================
module pipe
#(
    parameter [31:0] RESET = 32'h0000_0000
)
(
    input               clk,
    input               reset,                    // active low
    input               stall,
    output              exception,
    output [31:0]       pc_out,

    input               inst_mem_is_valid,
    input       [31: 0] inst_mem_read_data,
    output      [31: 0] inst_mem_address,
    output              inst_mem_en,              // week 3 (D1): IMEM read enable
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
    wire               dot4, rqrelu, relu, argmax, lp_setup, csr_read, ex_valid;   // week 3
    wire               ex_busy;                   // week 3 (D1)
    wire       [31: 0] execute_immediate;
    wire               alu, lui, jal, jalr, branch;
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

// Loads: the address is computed in EX and goes straight to the BRAM, whose
// registered output arrives in WB. Stores are written in WB.
assign dmem_write_address = wb_write_address;
assign dmem_read_address  = alu_operand1 + execute_immediate;
assign dmem_read_offset   = dmem_read_address[1:0];
assign dmem_read_ready    = mem_to_reg && !branch_stall;     // week 2: no wrong-path reads
assign dmem_write_ready   = wb_mem_write;
assign dmem_write_data    = wb_write_data;
assign dmem_write_byte    = wb_write_byte;
assign dmem_read_data     = dmem_read_data_temp;
// D1: while EX is busy the IMEM keeps its output word (BRAM enable low), so the
// instruction waiting in decode is still there in the next cycle
assign inst_mem_en        = !ex_busy;

IF_ID IF_ID_stage (
    .clk(clk), .reset(reset), .stall(stall),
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
    .illegal_inst_w(illegal_inst),
    .dot4_w(dot4), .rqrelu_w(rqrelu), .relu_w(relu), .argmax_w(argmax),
    .lp_setup_w(lp_setup), .csr_read_w(csr_read), .valid_w(ex_valid),
    .instruction_o(instruction)
);

// ---------------------------------------------------------------------------
// Register file: 31 x 32-bit (x0 is hard-wired to 0), read in EX.
// Bypass: if the instruction now in WB writes the register being read, use the
// value being written (it reaches regs[] only at the end of this cycle). This
// is the core's ONLY forwarding path, and it is enough: with 3 stages the
// producer of any operand is at most one stage ahead (in WB) when EX reads it.
// ---------------------------------------------------------------------------
wire wb_fwd_ok = !wb_stall && wb_alu_to_reg;
wire [31:0] wb_value = wb_mem_to_reg ? wb_read_data : wb_result;

assign reg_rdata1 = (src1_select == 5'd0) ? 32'h0 :
                    (wb_fwd_ok && wb_dest_reg_sel == src1_select) ? wb_value : regs[src1_select];
assign reg_rdata2 = (src2_select == 5'd0) ? 32'h0 :
                    (wb_fwd_ok && wb_dest_reg_sel == src2_select) ? wb_value : regs[src2_select];
// third read port, addressed by rd: the old rd for dot4 (V1) and argmax (B9)
assign reg_rdata3 = (dest_reg_sel == 5'd0) ? 32'h0 :
                    (wb_fwd_ok && wb_dest_reg_sel == dest_reg_sel) ? wb_value : regs[dest_reg_sel];

integer i;
always @(posedge clk or negedge reset) begin
    if (!reset) begin
        for (i = 1; i < 32; i = i + 1)
            regs[i] <= 32'h0;
    end
    else if (wb_alu_to_reg && !stall_read && !wb_stall && wb_dest_reg_sel != 5'd0) begin
        regs[wb_dest_reg_sel] <= wb_value;
    end
end

always @(posedge clk or negedge reset) begin
    if (!reset) stall_read <= 1'b1;
    else        stall_read <= stall;
end

// ---------------------------------------------------------------------------
// Week 3 (H2): performance counters. An instruction "retires" when it is in EX,
// is a real instruction (not a reset bubble), the pipeline is not stalled and
// it is not squashed by a taken branch. From EX nothing can stop it any more
// (this core has no traps), so counting here gives the same totals as counting
// in WB, one cycle earlier. A csrrs reads the counters in EX, so rdinstret
// sees every instruction before it, and none after it.
// ---------------------------------------------------------------------------
wire        ex_retire = ex_valid && !stall_read && !branch_stall && !ex_busy;  // D1: count once
wire [31:0] csr_rdata;
wire        csr_valid;                 // always 1 for a decoded csr_read
perf_counters u_perf (
    .clk(clk), .reset_n(reset),
    .retire(ex_retire), .retire_dot4(dot4),
    .csr_addr(execute_immediate[11:0]), .csr_rdata(csr_rdata), .csr_valid(csr_valid)
);

execute execute (
    .clk(clk), .reset(reset),
    .csr_read(csr_read), .csr_rdata(csr_rdata),
    .reg_rdata1(reg_rdata1), .reg_rdata2(reg_rdata2),
    .reg_rdata3(reg_rdata3), .dot4(dot4),
    .execute_imm(execute_immediate), .pc(pc), .fetch_pc(fetch_pc),
    .immediate_sel(immediate_sel), .mem_write(mem_write), .jal(jal), .jalr(jalr),
    .lui(lui), .alu(alu), .branch(branch), .arithsubtype(arithsubtype),
    .mem_to_reg(mem_to_reg), .stall_read(stall_read),
    .dest_reg_sel(dest_reg_sel), .alu_op(alu_operation), .dmem_raddr(dmem_read_offset),
    .wb_branch_i(wb_branch), .wb_branch_nxt_i(wb_branch_nxt),
    .alu_operand1(alu_operand1), .alu_operand2(alu_operand2),
    .write_address(write_address), .branch_stall(branch_stall),
    .next_pc(next_pc), .branch_taken(branch_taken),
    .wb_result(wb_result), .wb_mem_write(wb_mem_write), .wb_alu_to_reg(wb_alu_to_reg),
    .wb_dest_reg_sel(wb_dest_reg_sel), .wb_branch(wb_branch), .wb_branch_nxt(wb_branch_nxt),
    .wb_mem_to_reg(wb_mem_to_reg), .wb_read_address(wb_read_address),
    .mem_alu_operation(wb_alu_operation),
    .ex_busy(ex_busy)
);

// ---------------------------------------------------------------------------
// Week 3 (Y1): hardware loop (rtl/hw_loop_unit.v, docs/hwloop_spec.md).
// lp.setup is armed in EX: count = rs1, end = rs2, start = PC(lp.setup) + 4.
// The unit watches the PC being FETCHED; when it reaches the end address and
// iterations remain, the next fetch is the start address instead of PC + 4.
// So the jump back costs no instruction and no flushed cycle, unlike bne.
// ---------------------------------------------------------------------------
wire        redirect       = branch_taken && !branch_stall;   // taken branch/jump in EX
wire        loop_cfg_valid = lp_setup && !branch_stall && !stall_read;
wire        loop_jump, loop_active;
wire [31:0] loop_target;
hw_loop_unit u_hw_loop (
    .clk(clk), .reset_n(reset),
    .setup_valid(loop_cfg_valid), .setup_count(alu_operand1), .setup_end(reg_rdata2),
    .setup_pc(pc),
    .fetch_pc(fetch_pc), .fetch_advance(!stall_read && !ex_busy), .branch_taken(redirect),
    .loop_jump(loop_jump), .loop_target(loop_target), .loop_active(loop_active)
);

// PC update. Priority: a taken branch/jump in EX, then the loop jump, then PC + 4.
// With no loop armed this is exactly the week-2 line.
wire [31:0] seq_pc = loop_jump ? loop_target : fetch_pc + 4;
always @(posedge clk or negedge reset) begin
    if (!reset)
        fetch_pc <= RESET;
    else if (!stall_read && !ex_busy)                       // D1: hold while EX is busy
        fetch_pc <= redirect ? next_pc : seq_pc;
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

// Week 3: a NeuroRV instruction whose unit is not wired into the core yet is
// treated as illegal: a program that uses it too early lights the exception
// LED, so the mistake is visible, not a silent wrong answer. Each unit's
// commit removes its name here.
wire not_built_yet = rqrelu | relu | argmax;

// Exception: an illegal / misaligned instruction that really executes (it is
// in EX and not in the shadow of a taken branch). Sticky until reset.
reg exception_r;
always @(posedge clk or negedge reset) begin
    if (!reset)
        exception_r <= 1'b0;
    else if (!stall_read && (illegal_inst || not_built_yet) && !branch_stall)
        exception_r <= 1'b1;
end
assign exception = exception_r;

assign pc_out = fetch_pc;

endmodule
