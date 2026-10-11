`timescale 1ns/1ps

module hw_loop_unit (
    input             clk,
    input             reset_n,
    input             loop_cfg_valid,   // Active when CUSTOM1 executes
    input      [31:0] loop_cfg_data1,   // Iteration Count (rs1)
    input      [31:0] loop_cfg_data2,   // Loop End PC / Target (rs2)
    input      [31:0] ex_pc,             // PC of CUSTOM1 instruction
    input      [31:0] current_pc,       // Current PC in IF stage
    output            loop_jump_valid,  // Forces PC redirection
    output     [31:0] loop_target_pc    // Target PC (loop start)
);

    reg [31:0] loop_count;
    reg [31:0] loop_start_pc;
    reg [31:0] loop_end_pc;
    reg        loop_active;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            loop_count    <= 32'h0;
            loop_start_pc <= 32'h0;
            loop_end_pc   <= 32'h0;
            loop_active   <= 1'b0;
        end else if (loop_cfg_valid) begin
            loop_count    <= loop_cfg_data1;
            loop_end_pc   <= loop_cfg_data2;
            loop_start_pc <= ex_pc + 32'd4;
            loop_active   <= (loop_cfg_data1 > 32'd0);
        end else if (loop_active && (current_pc == loop_end_pc)) begin
            if (loop_count > 32'd1) begin
                loop_count <= loop_count - 32'd1;
            end else begin
                loop_active <= 1'b0;
            end
        end
    end

    assign loop_jump_valid = loop_active && (current_pc == loop_end_pc) && (loop_count > 32'd1);
    assign loop_target_pc  = loop_start_pc;
endmodule