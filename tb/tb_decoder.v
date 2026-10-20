`timescale 1ns/1ps
// tb_decoder.v - checks rtl/neurorv_decode.v against every vector written by
// tests/decode_ref.py (format per line: instruction expected_flags, hex;
// flags bit 0 dot4, 1 rqrelu, 2 relu, 3 argmax, 4 lp_setup, 5 csr_read,
// 6 illegal, 7 reads_rd).
//   iverilog -I rtl -o tb_decoder tb/tb_decoder.v rtl/neurorv_decode.v && vvp tb_decoder
module tb_decoder;
    reg  [31:0] vec [0:4095];
    reg  [31:0] instr;
    wire dot4, rqrelu, relu, argmax, lp_setup, csr_read, illegal, reads_rd;
    neurorv_decode dut (.instr(instr), .dot4(dot4), .rqrelu(rqrelu), .relu(relu),
        .argmax(argmax), .lp_setup(lp_setup), .csr_read(csr_read), .illegal(illegal),
        .reads_rd(reads_rd));
    wire [7:0] got = {reads_rd, illegal, csr_read, lp_setup, argmax, relu, rqrelu, dot4};
    integer i, n = 0, errors = 0;
    initial begin
        for (i = 0; i < 4096; i = i + 1) vec[i] = 32'hxxxxxxxx;
        $readmemh("tests/vectors/decode_vectors.hex", vec);
        for (i = 0; i < 4096 && vec[i] !== 32'hxxxxxxxx; i = i + 2) begin
            instr = vec[i];
            #1;
            if (got !== vec[i+1][7:0]) begin
                errors = errors + 1;
                if (errors <= 10)
                    $display("MISMATCH %08h: got %08b expected %08b", instr, got, vec[i+1][7:0]);
            end
            n = n + 1;
        end
        if (errors == 0) $display("PASS: %0d decoder cases", n);
        else             $display("FAIL: %0d of %0d decoder cases wrong", errors, n);
        $finish;
    end
endmodule
