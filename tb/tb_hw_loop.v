`timescale 1ns/1ps
// =============================================================================
// tb_hw_loop.v - tests rtl/hw_loop_unit.v inside a small model of the core's
// front end, so the unit sees fetch_pc exactly as it would in the real core:
//   - fetch is 2 instructions ahead of EX (fetch at P+8 when P is in EX)
//   - a taken branch in EX redirects fetch and squashes the 2 younger slots
//   - stall cycles freeze everything (fetch_advance = 0)
// The test records the PCs that EXECUTE (reach EX unsquashed) and compares
// them with the sequence the spec says (same rule as tests/hwloop_ref.py).
//
// Cases: count 0, 1, 2, 5, 100 (3-instruction body); 4-instruction body with
// random stalls; a taken branch inside the body on the same cycle as the loop
// jump; a second loop re-armed after the first ends.
//   iverilog -o tb_hw tb/tb_hw_loop.v rtl/hw_loop_unit.v && vvp tb_hw
// =============================================================================
module tb_hw_loop;
    reg clk = 0, reset_n = 0;
    always #5 clk = ~clk;

    // ---- the program: one entry per word address ----
    localparam NORM = 0, SETUP = 1, BR = 2;
    reg [1:0]  kind [0:255];
    reg [31:0] arg1 [0:255];        // SETUP: count   BR: target
    reg [31:0] arg2 [0:255];        // SETUP: end address

    // ---- front-end model ----
    reg  [31:0] fetch_pc, d_pc, e_pc;
    reg         d_ok, e_ok, advance;
    wire [1:0]  e_kind  = kind[e_pc[9:2]];
    wire        e_setup = e_ok && e_kind == SETUP;
    wire        e_br    = e_ok && e_kind == BR;
    wire        loop_jump, loop_active;
    wire [31:0] loop_target;

    hw_loop_unit dut (
        .clk(clk), .reset_n(reset_n),
        .setup_valid(e_setup && advance), .setup_count(arg1[e_pc[9:2]]),
        .setup_end(arg2[e_pc[9:2]]), .setup_pc(e_pc),
        .fetch_pc(fetch_pc), .fetch_advance(advance), .branch_taken(e_br),
        .loop_jump(loop_jump), .loop_target(loop_target), .loop_active(loop_active));

    // ---- what executed ----
    reg [31:0] got [0:1023];
    reg [31:0] want [0:1023];
    integer ng, nw, errors = 0, i, k, stall_pct;

    always @(posedge clk) if (reset_n && advance) begin
        if (e_ok) begin got[ng] = e_pc; ng = ng + 1; end
        if (e_br) begin                         // redirect, squash the two younger slots
            e_pc <= d_pc;     e_ok <= 0;
            d_pc <= fetch_pc; d_ok <= 0;
            fetch_pc <= arg1[e_pc[9:2]];
        end else begin
            e_pc <= d_pc;     e_ok <= d_ok;
            d_pc <= fetch_pc; d_ok <= 1;
            fetch_pc <= loop_jump ? loop_target : fetch_pc + 4;
        end
    end
    always @(negedge clk) advance = ($urandom % 100) >= stall_pct;

    task clear_prog;
        begin for (i = 0; i < 256; i = i + 1) begin kind[i] = NORM; arg1[i] = 0; arg2[i] = 0; end end
    endtask
    task add_want(input [31:0] pc); begin want[nw] = pc; nw = nw + 1; end endtask
    // run from PC 0x0F8 until `stop` has executed, then compare
    task run(input [31:0] stop, input [8*40-1:0] name);
        integer cycles;
        begin
            reset_n = 0; ng = 0;
            fetch_pc = 32'h0F8; d_pc = 0; e_pc = 0; d_ok = 0; e_ok = 0;
            @(negedge clk); reset_n = 1;
            cycles = 0;
            while ((ng == 0 || got[ng-1] != stop) && cycles < 5000) begin @(negedge clk); cycles = cycles + 1; end
            k = (ng == nw);
            for (i = 0; i < nw && i < ng; i = i + 1) if (got[i] !== want[i]) k = 0;
            if (k) $display("  ok   %0s (%0d instructions executed)", name, ng);
            else begin
                errors = errors + 1;
                $display("  FAIL %0s: executed %0d, expected %0d", name, ng, nw);
                for (i = 0; i < ng && i < 40; i = i + 1) $write("%h ", got[i][11:0]); $display("");
                for (i = 0; i < nw && i < 40; i = i + 1) $write("%h ", want[i][11:0]); $display("");
            end
        end
    endtask
    // simple loop: lp.setup at 0x100, body 0x104 .. end, N iterations, then 3 more
    task simple(input integer n, input [31:0] last, input integer stalls, input [8*40-1:0] name);
        integer it; reg [31:0] pc;
        begin
            clear_prog; stall_pct = stalls;
            kind[32'h100>>2] = SETUP; arg1[32'h100>>2] = n; arg2[32'h100>>2] = last;
            nw = 0; add_want(32'h0F8); add_want(32'h0FC); add_want(32'h100);
            for (it = 0; it < (n == 0 ? 1 : n); it = it + 1)
                for (pc = 32'h104; pc <= last; pc = pc + 4) add_want(pc);
            for (pc = last + 4; pc <= last + 12; pc = pc + 4) add_want(pc);
            run(last + 12, name);
        end
    endtask

    initial begin
        $display("hardware loop unit tests:");
        simple(0,   32'h10C, 0,  "count 0 runs once");
        simple(1,   32'h10C, 0,  "count 1");
        simple(2,   32'h10C, 0,  "count 2");
        simple(5,   32'h10C, 0,  "count 5");
        simple(100, 32'h10C, 0,  "count 100");
        simple(7,   32'h110, 30, "4-instr body, 30% stalls");
        simple(50,  32'h10C, 60, "count 50, 60% stalls");

        // taken branch inside the body: 0x108 jumps over 0x10C to the end 0x110.
        // When the branch is in EX, fetch is AT the end address: the branch wins.
        clear_prog; stall_pct = 0;
        kind[32'h100>>2] = SETUP; arg1[32'h100>>2] = 3; arg2[32'h100>>2] = 32'h110;
        kind[32'h108>>2] = BR;    arg1[32'h108>>2] = 32'h110;
        nw = 0; add_want(32'h0F8); add_want(32'h0FC); add_want(32'h100);
        for (k = 0; k < 3; k = k + 1) begin add_want(32'h104); add_want(32'h108); add_want(32'h110); end
        add_want(32'h114); add_want(32'h118);
        run(32'h118, "branch inside body beats loop jump");

        // re-arm: a second lp.setup right after the first loop
        clear_prog; stall_pct = 20;
        kind[32'h100>>2] = SETUP; arg1[32'h100>>2] = 2; arg2[32'h100>>2] = 32'h10C;
        kind[32'h110>>2] = SETUP; arg1[32'h110>>2] = 3; arg2[32'h110>>2] = 32'h11C;
        nw = 0; add_want(32'h0F8); add_want(32'h0FC); add_want(32'h100);
        for (k = 0; k < 2; k = k + 1) begin add_want(32'h104); add_want(32'h108); add_want(32'h10C); end
        add_want(32'h110);
        for (k = 0; k < 3; k = k + 1) begin add_want(32'h114); add_want(32'h118); add_want(32'h11C); end
        add_want(32'h120); add_want(32'h124);
        run(32'h124, "second loop re-armed");

        if (errors == 0) $display("PASS: all hardware-loop cases");
        else             $display("FAIL: %0d cases", errors);
        $finish;
    end
endmodule
