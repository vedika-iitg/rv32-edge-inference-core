`timescale 1ns/1ps
// =============================================================================
// hw_loop_unit.v - zero-overhead hardware loop (one level).
//
//   lp.setup rs1, rs2      (custom-1, funct3 000, docs/isa.md)
//     rs1 = iteration count N, rs2 = address of the LAST body instruction
//     body = PC_setup+4 .. rs2, runs N times; full rules in docs/hwloop_spec.md
//
// Every time fetch reaches the last body instruction and iterations remain,
// the unit redirects fetch to the first body instruction, so the loop costs
// no branch instruction and no 2-cycle taken-branch bubble.
//
// Week 2 (Yukta): the Milestone 3 TODOs are done:
//   - the count only moves when fetch really advances (fetch_advance), so a
//     stall cannot eat an iteration
//   - a taken branch/jump in EX this cycle wins: fetch goes to the branch
//     target, and the fetch of the end address that it squashes is NOT
//     counted (at_end is gated with !branch_taken)
//   - N = 0 behaves like N = 1 (the body is already in the pipeline when
//     lp.setup executes, so it cannot be skipped cheaply)
// Test: tb/tb_hw_loop.v (count 0/1/2/5/100, stalls, branch in the body, re-arm).
// =============================================================================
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
