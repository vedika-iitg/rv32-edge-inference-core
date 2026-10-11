`timescale 1ns/1ps

`include "neurorv_ops.vh"

module IF_ID
#(
    parameter [31:0] RESET = 32'h0000_0000
)
(
    input         clk,
    input         reset,
    input  [31:0] instruction_i,
    input  [31:0] fetch_pc_i,
    input  [31:0] next_pc_i,
    input         branch_taken_i,
    input         wb_stall_i,

    // Register File Read Outputs to EX
    output [31:0] reg_rdata1_o,
    output [31:0] reg_rdata2_o,
    output [31:0] reg_rdata3_o,        // NEW: rd/accumulator read port (rs3)
    output [31:0] execute_imm_o,
    output [31:0] pc_o,
    output [31:0] fetch_pc_o,

    // Control Unit Outputs
    output        immediate_sel_o,
    output        mem_write_o,
    output        jal_o,
    output        jalr_o,
    output        lui_o,
    output        alu_o,
    output        branch_o,
    output        arithsubtype_o,
    output        mem_to_reg_o,
    output        stall_read_o,

    // NEW: Neural Custom Instruction Decodes
    output        dot4_enable_o,
    output        requant_enable_o,
    output        relu_enable_o,
    output        argmax_enable_o,
    output        custom_select_o,
    output        loop_setup_o,       // CUSTOM1 (Hardware loop config)
    output        illegal_custom_o,

    output [4:0]  dest_reg_sel_o,
    output [2:0]  alu_op_o,
    output [1:0]  dmem_raddr_o
);


    // PC Register & Fetch Logic
    reg [31:0] pc_reg;
    always @(posedge clk or negedge reset) begin
        if (!reset)
            pc_reg <= RESET;
        else if (!wb_stall_i)
            pc_reg <= branch_taken_i ? next_pc_i : pc_reg + 4;
    end

    assign fetch_pc_o = pc_reg;
    assign pc_o       = pc_reg;

    // Instruction Field Extraction
    wire [6:0] opcode = instruction_i[6:0];
    wire [4:0] rd     = instruction_i[11:7];
    wire [2:0] funct3 = instruction_i[14:12];
    wire [4:0] rs1    = instruction_i[19:15];
    wire [4:0] rs2    = instruction_i[24:20];
    wire [4:0] rs3    = instruction_i[11:7]; // Reusing rd field or custom encoding for rs3 (accumulator)

    assign dest_reg_sel_o = rd;
    assign alu_op_o       = funct3;
    assign dmem_raddr_o   = pc_reg[1:0];

    // Custom Instruction Decodes
    wire [6:0] funct7 = instruction_i[31:25];
    wire is_custom0 = (opcode == `OP_CUSTOM0) && (funct7 == 7'b0000000);
    wire is_custom1 = (opcode == `OP_CUSTOM1) && (funct7 == 7'b0000000)
                                              && (funct3 == `F3_LP_SETUP);

    assign dot4_enable_o    = is_custom0 && (funct3 == `F3_DOT4);
    assign requant_enable_o = is_custom0 && (funct3 == `F3_RQRELU);
    assign relu_enable_o    = is_custom0 && (funct3 == `F3_RELU);
    assign argmax_enable_o  = is_custom0 && (funct3 == `F3_ARGMAX);
    assign custom_select_o  = dot4_enable_o | requant_enable_o
                            | relu_enable_o | argmax_enable_o;
    assign loop_setup_o     = is_custom1;

    // Reserved funct3 / funct7 values must not silently write 0.
    assign illegal_custom_o = ((opcode == `OP_CUSTOM0) && !custom_select_o)
                            || ((opcode == `OP_CUSTOM1) && !is_custom1);

    // Standard RISC-V Decoder
    assign alu_o           = (opcode == 7'b0110011);
    assign immediate_sel_o = (opcode == 7'b0010011) || (opcode == 7'b0000011) || (opcode == 7'b0100011);
    assign mem_write_o     = (opcode == 7'b0100011);
    assign mem_to_reg_o    = (opcode == 7'b0000011);
    assign jal_o           = (opcode == 7'b1101111);
    assign jalr_o          = (opcode == 7'b1100111);
    assign lui_o           = (opcode == 7'b0110111);
    assign branch_o        = (opcode == 7'b1100011);
    assign arithsubtype_o  = instruction_i[30];
    assign stall_read_o    = 1'b0;

    // Immediate Generator
    reg [31:0] imm;
    always @(*) begin
        case (opcode)
            7'b0010011, 7'b0000011, 7'b1100111: // I-type
                imm = {{20{instruction_i[31]}}, instruction_i[31:20]};
            7'b0100011: // S-type
                imm = {{20{instruction_i[31]}}, instruction_i[31:25], instruction_i[11:7]};
            7'b1100011: // B-type
                imm = {{20{instruction_i[31]}}, instruction_i[7], instruction_i[31:25], instruction_i[11:8], 1'b0};
            7'b0110111: // U-type (LUI)
                imm = {instruction_i[31:12], 12'h0};
            default:
                imm = 32'h0;
        endcase
    end
    assign execute_imm_o = imm;

    // Register File with 3 Read Ports (rs1, rs2, rs3)
    reg [31:0] reg_file [31:0];
    integer i;
    initial begin
        for (i = 0; i < 32; i = i + 1) reg_file[i] = 32'h0;
    end

    // Read ports (x0 is hardwired to 0)
    assign reg_rdata1_o = (rs1 == 5'h0) ? 32'h0 : reg_file[rs1];
    assign reg_rdata2_o = (rs2 == 5'h0) ? 32'h0 : reg_file[rs2];
    assign reg_rdata3_o = (rs3 == 5'h0) ? 32'h0 : reg_file[rs3];

    // Synchronous Write Port (driven from WB stage data)
    // (Connect write-back wire from pipe.v here)

endmodule
