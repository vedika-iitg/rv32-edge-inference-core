`timescale 1ns/1ps
module tb_top_uart;
    localparam CPB = 16;                       // fast simulation (real board: 868)
    reg clk = 0, cpu_resetn = 0, btnc = 0, rx_line = 1;
    wire tx_line; wire [7:0] led;
    top_uart #(.CLKS_PER_BIT(CPB)) dut (.clk(clk), .cpu_resetn(cpu_resetn), .btnc(btnc),
        .uart_rx_in(rx_line), .uart_tx_out(tx_line), .led(led));
    always #5 clk = ~clk;

    // monitor: decode what the board transmits
    wire mon_valid; wire [7:0] mon_data;
    uart_rx #(.CLKS_PER_BIT(CPB)) mon (.clk(clk), .rst(1'b0), .rx(tx_line), .valid(mon_valid), .data(mon_data));
    reg [7:0] got [0:31]; integer n = 0;
    always @(posedge clk) if (mon_valid) begin got[n] = mon_data; n = n + 1; end

    task send_byte(input [7:0] b); integer i; begin
        rx_line = 0; repeat (CPB) @(posedge clk);
        for (i = 0; i < 8; i = i + 1) begin rx_line = b[i]; repeat (CPB) @(posedge clk); end
        rx_line = 1; repeat (CPB) @(posedge clk);
    end endtask

    integer errors = 0;
    initial begin
        #100 cpu_resetn = 1;
        repeat (CPB*12*8) @(posedge clk);       // wait for "hello\r\n"
        send_byte("A"); send_byte("B");
        repeat (CPB*40) @(posedge clk);
        if (got[0]!=="h" || got[1]!=="e" || got[2]!=="l" || got[3]!=="l" || got[4]!=="o"
            || got[5]!==8'h0D || got[6]!==8'h0A) errors = errors + 1;
        if (got[7]!=="A" || got[8]!=="B") errors = errors + 1;
        if (errors == 0) $display("PASS: board printed hello and echoed A, B (%0d bytes)", n);
        else $display("FAIL: errors=%0d n=%0d first bytes: %h %h %h %h %h %h %h %h %h", errors, n,
                      got[0],got[1],got[2],got[3],got[4],got[5],got[6],got[7],got[8]);
        $finish;
    end
endmodule
