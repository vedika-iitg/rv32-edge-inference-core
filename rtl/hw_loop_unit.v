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
// Ports frozen for Milestone 2 (11 Oct 2026). Owner: Yukta.
// Changes from the draft (audit-log.md finding 11), body to finish in Milestone 3:
//   - setup_pc comes from the ID/EX register (PC of the lp.setup itself),
//     not fetch_pc, which runs ahead of EX
//   - fetch_advance: only count when fetch really moves on (not during a stall)
//   - branch_taken: a real taken branch/jump in EX wins over the loop jump
//   - loop_active output so the core (and counters) can see the loop state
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
    reg [31:0] loop_count;
    reg [31:0] loop_start_pc;
    reg [31:0] loop_end_pc;
    reg        active;

    wire at_end = active && (fetch_pc == loop_end_pc);

    // Draft body, unchanged apart from signal names.
    // TODO(Yukta, Milestone 3): qualify the decrement with fetch_advance and
    // give branch_taken priority; then run tb/tb_hw_loop.v against tests/hwloop_ref.py.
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
            active        <= (setup_count > 32'd0);
        end else if (at_end) begin
            if (loop_count > 32'd1)
                loop_count <= loop_count - 32'd1;
            else
                active <= 1'b0;
        end
    end

    assign loop_jump   = at_end && (loop_count > 32'd1);
    assign loop_target = loop_start_pc;
    assign loop_active = active;
endmodule
