`timescale 1ns/1ps
// =============================================================================
// perf_counters.v - cycle / instruction / DOT4 counters, read with csrrs.
//
//   rdcycle   rd  -> csrrs rd, 0xC00, x0   clock cycles since reset
//   rdinstret rd  -> csrrs rd, 0xC02, x0   instructions retired
//   csrr rd,0xC03                          DOT4 instructions retired (Goal)
//
// These numbers ARE the project's result (speedup = plain cycles / DOT4
// cycles), so they must be exact: tb/tb_perf_counters.v checks every one.
// The read is combinational: csr_rdata is valid in the same EX cycle as
// csr_addr, and EX puts it on the result mux when the decoder's csr_read is 1.
// Ports frozen 11 Oct; body week 2. Owner: Hasini.
// =============================================================================
`include "neurorv_ops.vh"

module perf_counters (
    input             clk,
    input             reset_n,       // active-low, same reset as the core
    input             retire,        // 1 when an instruction leaves WB (not a bubble / squashed)
    input             retire_dot4,   // 1 when the retiring instruction is a dot4
    input      [11:0] csr_addr,      // instruction[31:20] of the csrrs in EX
    output reg [31:0] csr_rdata,     // counter value for the result mux
    output            csr_valid      // 1 if csr_addr is one of ours (else illegal)
);
    reg [31:0] cycle_cnt, instret_cnt, dot4_cnt;

    // 32 bits wrap after 2^32 / 100 MHz = 43 s; one MNIST digit is well under
    // a second, so C code can subtract two readings safely (unsigned wrap).
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            cycle_cnt   <= 32'd0;
            instret_cnt <= 32'd0;
            dot4_cnt    <= 32'd0;
        end else begin
            cycle_cnt <= cycle_cnt + 32'd1;
            if (retire)               instret_cnt <= instret_cnt + 32'd1;
            if (retire && retire_dot4) dot4_cnt   <= dot4_cnt + 32'd1;
        end
    end

    assign csr_valid = (csr_addr == `CSR_CYCLE) || (csr_addr == `CSR_INSTRET) ||
                       (csr_addr == `CSR_HPM3_DOT4);

    always @(*) begin
        case (csr_addr)
            `CSR_CYCLE:     csr_rdata = cycle_cnt;
            `CSR_INSTRET:   csr_rdata = instret_cnt;
            `CSR_HPM3_DOT4: csr_rdata = dot4_cnt;
            default:        csr_rdata = 32'd0;
        endcase
    end
endmodule
