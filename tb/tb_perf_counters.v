`timescale 1ns/1ps
// tb_perf_counters.v - drives random retire / retire_dot4 patterns for
// 10,000 cycles, keeps its own count, and checks all three counters every
// cycle through the csr_addr read port; also checks csr_valid and reset.
//   iverilog -I rtl -o tb_pc tb/tb_perf_counters.v rtl/perf_counters.v && vvp tb_pc
`include "neurorv_ops.vh"
module tb_perf_counters;
    reg clk = 0, reset_n = 0, retire = 0, retire_dot4 = 0;
    reg [11:0] csr_addr = `CSR_CYCLE;
    wire [31:0] csr_rdata;
    wire csr_valid;
    always #5 clk = ~clk;
    perf_counters dut (.clk(clk), .reset_n(reset_n), .retire(retire), .retire_dot4(retire_dot4),
                       .csr_addr(csr_addr), .csr_rdata(csr_rdata), .csr_valid(csr_valid));

    reg [31:0] m_cycle = 1, m_instret = 0, m_dot4 = 0;   // cycle: one rising edge passes before the first check
    integer i, errors = 0;
    task expect(input [11:0] a, input [31:0] want, input [8*8-1:0] name);
        begin
            csr_addr = a; #1;
            if (csr_rdata !== want || csr_valid !== 1'b1) begin
                errors = errors + 1;
                if (errors <= 10) $display("MISMATCH %0s at cycle %0d: got %0d expected %0d", name, i, csr_rdata, want);
            end
        end
    endtask
    initial begin
        repeat (3) @(negedge clk);
        reset_n = 1;
        for (i = 0; i < 10000; i = i + 1) begin
            @(negedge clk);
            // everything sampled at the last rising edge is now in the counters
            expect(`CSR_CYCLE,     m_cycle,   "cycle");
            expect(`CSR_INSTRET,   m_instret, "instret");
            expect(`CSR_HPM3_DOT4, m_dot4,    "dot4");
            retire      = ($random & 3) != 0;          // about 75% of cycles retire
            retire_dot4 = ($random & 1);               // sometimes high without retire: must not count
            m_cycle = m_cycle + 1;
            if (retire) m_instret = m_instret + 1;
            if (retire && retire_dot4) m_dot4 = m_dot4 + 1;
        end
        csr_addr = 12'hC01; #1;                        // not one of ours
        if (csr_valid !== 1'b0) begin errors = errors + 1; $display("csr_valid wrong for 0xC01"); end
        csr_addr = 12'hB00; #1;
        if (csr_valid !== 1'b0) begin errors = errors + 1; $display("csr_valid wrong for 0xB00"); end
        reset_n = 0; #1; csr_addr = `CSR_CYCLE; #1;
        if (csr_rdata !== 0) begin errors = errors + 1; $display("cycle not cleared by reset"); end
        if (errors == 0) $display("PASS: perf counters, 10000 cycles x 3 counters, instret = %0d, dot4 = %0d", m_instret, m_dot4);
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
