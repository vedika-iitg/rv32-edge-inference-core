`timescale 1ns/1ps
// [NeuroRV-HWLOOP] also prints the hardware-loop signals. Runs sw/hidden_neuron*.S and prints one CSV line per clock cycle (sampled at
// the falling edge, after all combinational logic has settled).
module tb_trace;
reg clk = 0, reset = 0;
always #5 clk = ~clk;                       // 100 MHz

wire [31:0] imem_addr, imem_data, dmem_rdata, dmem_raddr, dmem_waddr, dmem_wdata;
wire [3:0]  dmem_wstrb;
wire        imem_en, dmem_re, dmem_we, exception;
wire [31:0] pc_out;

pipe DUT (.clk(clk), .reset(reset), .stall(1'b0), .exception(exception), .pc_out(pc_out),
    .inst_mem_is_valid(1'b1), .inst_mem_read_data(imem_data), .inst_mem_address(imem_addr),
    .inst_mem_en(imem_en),
    .dmem_read_data_temp(dmem_rdata), .dmem_write_valid(1'b1), .dmem_read_valid(1'b1),
    .dmem_read_ready(dmem_re), .dmem_read_address(dmem_raddr),
    .dmem_write_ready(dmem_we), .dmem_write_address(dmem_waddr),
    .dmem_write_data(dmem_wdata), .dmem_write_byte(dmem_wstrb));
instr_mem IMEM (.clk(clk), .en(imem_en), .pc(imem_addr), .instr(imem_data));
data_mem  DMEM (.clk(clk), .re(dmem_re), .raddr(dmem_raddr), .rdata(dmem_rdata),
                .we(dmem_we), .waddr(dmem_waddr), .wdata(dmem_wdata), .wstrb(dmem_wstrb));

integer cyc = 0;
wire wfo = !DUT.wb_stall && DUT.wb_alu_to_reg;
wire f1 = wfo && DUT.src1_select  != 0 && DUT.wb_dest_reg_sel == DUT.src1_select;
wire f2 = wfo && DUT.src2_select  != 0 && DUT.wb_dest_reg_sel == DUT.src2_select;
wire f3 = wfo && DUT.dest_reg_sel != 0 && DUT.wb_dest_reg_sel == DUT.dest_reg_sel;
wire regwe = DUT.wb_alu_to_reg && !DUT.stall_read && !DUT.wb_stall && DUT.wb_dest_reg_sel != 0;

initial begin
    $dumpfile("trace.vcd"); $dumpvars(0, tb_trace);
    $display("cyc,F_pc,stall_read,D_pc,D_instr,E_pc,E_rs1,E_rs2,E_rd,f1,f2,f3,rdata1,rdata2,rdata3,ex_busy,rq_phase,branch_taken,branch_stall,next_pc,dmem_re,dmem_raddr,W_pc,W_bubble,wb_stall,wb_alu_to_reg,wb_mem_to_reg,wb_rd,regwe,reg_wdata,dmem_we,dmem_waddr,dmem_wdata,dmem_wstrb,alu_op1,alu_op2,ex_result,wb_result,wb_read_data,execute_imm,rq_prod_hi,rq_prod_lo,lp_setup,loop_active,loop_count,loop_jump,loop_target");
    #22 reset = 1;
    repeat (60) begin
        @(negedge clk);
        cyc = cyc + 1;
        $display("%0d,%h,%0d,%h,%h,%h,%0d,%0d,%0d,%0d,%0d,%0d,%h,%h,%h,%0d,%0d,%0d,%0d,%h,%0d,%h,%h,%0d,%0d,%0d,%0d,%0d,%0d,%h,%0d,%h,%h,%b,%h,%h,%h,%h,%h,%h,%h,%h,%0d,%0d,%0d,%0d,%h",
            cyc, DUT.fetch_pc, DUT.stall_read, DUT.inst_fetch_pc, DUT.instruction, DUT.pc,
            DUT.src1_select, DUT.src2_select, DUT.dest_reg_sel, f1, f2, f3,
            DUT.reg_rdata1, DUT.reg_rdata2, DUT.reg_rdata3,
            DUT.ex_busy, DUT.rq_phase, DUT.branch_taken, DUT.branch_stall, DUT.next_pc,
            dmem_re, dmem_raddr, DUT.dbg_wb_pc, DUT.dbg_wb_bubble, DUT.wb_stall,
            DUT.wb_alu_to_reg, DUT.wb_mem_to_reg, DUT.wb_dest_reg_sel, regwe,
            DUT.wb_mem_to_reg ? DUT.wb_read_data : DUT.wb_result,
            dmem_we, dmem_waddr, dmem_wdata, dmem_wstrb,
            DUT.alu_operand1, DUT.alu_operand2, DUT.execute.ex_result, DUT.wb_result, DUT.wb_read_data,
            DUT.execute_immediate, DUT.execute.rq_prod[63:32], DUT.execute.rq_prod[31:0],
            DUT.lpsetup && !DUT.branch_stall, DUT.loop_active, DUT.loop_count, DUT.loop_jump, DUT.loop_target);
    end
    $display("RESULT a3=%0d a4=%0d mem[0x300]=%h exception=%0d", DUT.regs[13], DUT.regs[14], DMEM.dmem[32'h300>>2], exception);
    $finish;
end
endmodule
