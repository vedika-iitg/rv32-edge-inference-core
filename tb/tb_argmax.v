`timescale 1ns/1ps
// tb_argmax.v - rtl/argmax_unit.v against tests/vectors/argmax_vectors.hex,
// then a full 10-score ARGMAX run on a few score lists, as C will do it.
//   iverilog -o tb_am tb/tb_argmax.v rtl/argmax_unit.v && vvp tb_am
module tb_argmax;
    reg  [31:0] cur, score, idx;
    wire [31:0] next;
    argmax_unit dut (.cur(cur), .score(score), .idx(idx), .next(next));

    reg [31:0] v [0:4*20000-1];
    reg signed [15:0] s [0:9];
    integer i, k, n = 0, errors = 0, best;
    task run10(input integer want);            // 10 steps from the start value
        begin
            cur = 32'h80000000;
            for (k = 0; k < 10; k = k + 1) begin
                score = {16'hABCD, s[k]}; idx = k; #1; cur = next;
            end
            if (cur[15:0] !== want) begin
                errors = errors + 1;
                $display("10-SCORE MISMATCH: got index %0d expected %0d", cur[15:0], want);
            end
        end
    endtask
    initial begin
        for (i = 0; i < 80000; i = i + 1) v[i] = 32'hxxxxxxxx;
        $readmemh("tests/vectors/argmax_vectors.hex", v);
        for (i = 0; v[i] !== 32'hxxxxxxxx; i = i + 4) begin
            cur = v[i]; score = v[i+1]; idx = v[i+2]; #1;
            if (next !== v[i+3]) begin
                errors = errors + 1;
                if (errors <= 10) $display("MISMATCH cur=%h score=%h idx=%h: got %h expected %h", cur, score, idx, next, v[i+3]);
            end
            n = n + 1;
        end
        // whole digits: largest in the middle, a tie (first wins), all negative
        s[0]=-5; s[1]=3; s[2]=-21575; s[3]=18845; s[4]=0; s[5]=7; s[6]=18845; s[7]=1; s[8]=2; s[9]=-1;
        run10(3);
        for (k = 0; k < 10; k = k + 1) s[k] = -100 - k;  s[9] = -99;
        run10(9);
        for (k = 0; k < 10; k = k + 1) s[k] = -32768;
        run10(0);
        if (errors == 0) $display("PASS: %0d argmax steps + 3 full 10-score runs", n);
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
