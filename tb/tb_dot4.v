`timescale 1ns/1ps
// tb_dot4.v - checks dot4_unit against tests/vectors/dot4_vectors.hex
// (10 edge cases + 10,000 random cases from model/dot4_ref.py).
//
//   iverilog -o tb_dot4 tb/tb_dot4.v rtl/dot4_unit.v && vvp tb_dot4
//   (Vivado: add both files, put dot4_vectors.hex in the simulation directory)
module tb_dot4;
    localparam N_MAX = 20000;

    reg  [31:0] vec [0:4*N_MAX-1];      // acc, a, b, expected per case
    reg  [31:0] a, b, acc;
    wire [31:0] result;
    integer i, n, errors;

    dot4_unit dut (.a(a), .b(b), .acc(acc), .result(result));

    initial begin
        for (i = 0; i < 4*N_MAX; i = i + 1) vec[i] = 32'hxxxxxxxx;
        $readmemh("tests/vectors/dot4_vectors.hex", vec);
        errors = 0;
        n = 0;
        for (i = 0; i < N_MAX && vec[4*i] !== 32'hxxxxxxxx; i = i + 1) begin
            acc = vec[4*i];
            a   = vec[4*i + 1];
            b   = vec[4*i + 2];
            #1;
            if (result !== vec[4*i + 3]) begin
                errors = errors + 1;
                if (errors <= 10)
                    $display("FAIL case %0d: acc=%h a=%h b=%h got=%h want=%h",
                             i, acc, a, b, result, vec[4*i + 3]);
            end
            n = n + 1;
        end
        if (errors == 0) $display("PASS: %0d DOT4 cases", n);
        else             $display("FAILED: %0d of %0d DOT4 cases", errors, n);
        $finish;
    end
endmodule
