`timescale 1ns/1ps
// tb_board_io.v - unit test of rtl/board_io.v: LED write/read-back, switch
// synchroniser, button debounce (a bouncing press counts once) and the
// write-1-to-clear PRESSED register.
//   iverilog -o sim_out/tb_io tb/tb_board_io.v rtl/board_io.v && vvp -n sim_out/tb_io
module tb_board_io;
    reg clk = 0, reset_n = 0;
    always #5 clk = ~clk;
    reg         wr_en = 0, rd_en = 0;
    reg  [3:0]  wr_off = 0, rd_off = 0;
    reg  [31:0] wr_data = 0;
    wire [31:0] rd_data;
    reg  [15:0] sw = 0;
    reg  [4:0]  btn = 0;
    wire [13:0] led;
    integer errors = 0, i;

    board_io #(.DEBOUNCE_BITS(3)) dut (
        .clk(clk), .reset_n(reset_n), .wr_en(wr_en), .wr_offset(wr_off), .wr_data(wr_data),
        .rd_en(rd_en), .rd_offset(rd_off), .rd_data(rd_data), .sw(sw), .btn(btn), .led(led));

    task wr(input [3:0] off, input [31:0] d);
        begin @(negedge clk); wr_en = 1; wr_off = off; wr_data = d; @(negedge clk); wr_en = 0; end
    endtask
    task rd(input [3:0] off, output [31:0] d);
        begin @(negedge clk); rd_en = 1; rd_off = off; @(negedge clk); rd_en = 0; d = rd_data; end
    endtask
    task check(input [8*24-1:0] what, input [31:0] got, input [31:0] exp);
        if (got !== exp) begin errors = errors + 1; $display("FAIL %0s: got %h, expected %h", what, got, exp); end
    endtask

    reg [31:0] d;
    initial begin
        repeat (3) @(posedge clk); reset_n = 1;
        rd(4'h0, d); check("LED after reset", d, 0);
        wr(4'h0, 32'hFFFF_A5C3); check("LED pins", led, 14'h25C3);
        rd(4'h0, d); check("LED read-back", d, 32'h25C3);
        wr(4'h4, 32'h0);  check("write to SW ignored", led, 14'h25C3);

        sw = 16'h8005; repeat (3) @(posedge clk);
        rd(4'h4, d); check("SW", d, 32'h8005);

        rd(4'hC, d); check("no press yet", d, 0);
        // BTNC (bit 0) bounces for a while, then stays down
        for (i = 0; i < 6; i = i + 1) begin btn[0] = ~btn[0]; repeat (1) @(posedge clk); end
        btn[0] = 1; repeat (40) @(posedge clk);
        rd(4'h8, d); check("BTN level", d, 32'h1);
        rd(4'hC, d); check("PRESSED once", d, 32'h1);
        rd(4'hC, d); check("a read does not clear", d, 32'h1);
        wr(4'hC, 32'h1);
        rd(4'hC, d); check("PRESSED cleared", d, 0);
        btn[0] = 0; repeat (40) @(posedge clk);
        rd(4'hC, d); check("release is not a press", d, 0);
        btn[4] = 1; repeat (40) @(posedge clk); btn[4] = 0; repeat (40) @(posedge clk);
        btn[1] = 1; repeat (40) @(posedge clk); btn[1] = 0; repeat (40) @(posedge clk);
        rd(4'hC, d); check("BTNU and BTNR kept", d, 32'h12);
        wr(4'hC, 32'h10);
        rd(4'hC, d); check("clear only BTNU", d, 32'h2);

        if (errors == 0) $display("PASS: board_io (LEDs, switches, debounced buttons)");
        else             $display("FAIL: board_io, %0d errors", errors);
        $finish;
    end
endmodule
