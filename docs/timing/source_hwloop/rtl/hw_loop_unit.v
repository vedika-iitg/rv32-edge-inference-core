`timescale 1ns/1ps
// [NeuroRV-HWLOOP] Reference version of milestone2-kit/rtl/hw_loop_unit.v with
// the Milestone 3 TODOs filled in, used ONLY to draw the hardware-loop timing
// diagram. Same ports as the kit file plus loop_count_o (for the trace).
// Yukta writes the real module; compare its waveform with this one.
module hw_loop_unit (
    input             clk,
    input             reset_n,
    input             setup_valid,
    input      [31:0] setup_count,
    input      [31:0] setup_end,
    input      [31:0] setup_pc,
    input      [31:0] fetch_pc,
    input             fetch_advance,
    input             branch_taken,
    output            loop_jump,
    output     [31:0] loop_target,
    output            loop_active,
    output     [31:0] loop_count_o
);
    reg [31:0] loop_count, loop_start_pc, loop_end_pc;
    reg        active;

    // fetch is at the last body instruction, the PC really moves this cycle,
    // and no taken branch in EX is redirecting fetch at the same time
    wire at_end = active && (fetch_pc == loop_end_pc) && fetch_advance && !branch_taken;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            loop_count <= 32'h0; loop_start_pc <= 32'h0; loop_end_pc <= 32'h0; active <= 1'b0;
        end else if (setup_valid) begin
            loop_count    <= setup_count;
            loop_end_pc   <= setup_end;
            loop_start_pc <= setup_pc + 32'd4;
            active        <= (setup_count > 32'd0);
        end else if (at_end) begin
            if (loop_count > 32'd1) loop_count <= loop_count - 32'd1;
            else                    active     <= 1'b0;
        end
    end

    assign loop_jump    = at_end && (loop_count > 32'd1);
    assign loop_target  = loop_start_pc;
    assign loop_active  = active;
    assign loop_count_o = loop_count;
endmodule
