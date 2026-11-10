`timescale 1ns/1ps

module hw_loop_unit (
    input             clk,
    input             reset_n,
    // from EX: lp.setup executing this cycle (and not squashed)
    input             setup_valid,
    input      [31:0] setup_count,      // rs1 value
    input      [31:0] setup_end,        // rs2 value: address of the last body instruction
    input      [31:0] setup_pc,         // PC of the lp.setup instruction (ID/EX register)
    // from fetch / EX
    input      [31:0] fetch_pc,         // PC being fetched this cycle
    input             fetch_advance,    // 1 when the PC register updates this cycle (no stall)
    input             branch_taken,     // taken branch/jump redirect from EX this cycle
    // to the PC mux
    output            loop_jump,        // 1: next PC = loop_target instead of PC+4
    output     [31:0] loop_target,      // first body instruction = setup_pc + 4
    output            loop_active
);
    reg [31:0] loop_count;              // iterations still to START, including the current one
    reg [31:0] loop_start_pc;
    reg [31:0] loop_end_pc;
    reg        active;

    // fetch is at the last body instruction, and no branch is redirecting it
    wire at_end = active && (fetch_pc == loop_end_pc) && !branch_taken;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            loop_count    <= 32'h0;
            loop_start_pc <= 32'h0;
            loop_end_pc   <= 32'h0;
            active        <= 1'b0;
        end else if (setup_valid) begin
            loop_count    <= setup_count;
            loop_end_pc   <= setup_end;
            loop_start_pc <= setup_pc + 32'd4;
            active        <= 1'b1;                    // N = 0 runs once, like N = 1
        end else if (at_end && fetch_advance) begin
            if (loop_count > 32'd1)
                loop_count <= loop_count - 32'd1;     // jump back, one fewer to go
            else
                active <= 1'b0;                       // last iteration: fall through
        end
    end

    assign loop_jump   = at_end && (loop_count > 32'd1);
    assign loop_target = loop_start_pc;
    assign loop_active = active;
endmodule
