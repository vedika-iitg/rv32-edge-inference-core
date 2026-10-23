`timescale 1ns/1ps
// =============================================================================
// tb_soc.v - runs a C program on the whole system (core + memories + UART +
// 7-seg) and acts as the laptop on the other end of the UART.
//
//   - decodes every byte the program sends on uart_tx and prints it
//   - optionally types the bytes in RX_TEXT into uart_rx (after the program
//     has printed its first line), one byte at a time
//   - week 3 (Yukta): then optionally sends a binary file, +RXHEX=file.hex
//     (one byte per line, at most 4096), e.g. an MNIST image made by
//     tools/send_image.py --write-hex
//   - at the end prints the 7-segment VALUE register and a PASS/FAIL line:
//     PASS if the program printed EXPECT and no exception / bus error happened
//
// Run (from the repo root, after `make -C sw hello`):
//   cp sw/build/hello/*.hex .
//   iverilog -g2012 -I rtl/core -o tb_soc tb/tb_soc.v rtl/soc.v rtl/memory.v \
//       rtl/mmio_decoder.v rtl/uart_peripheral.v rtl/uart_tx.v rtl/uart_rx.v \
//       rtl/seven_seg_peripheral.v rtl/core/pipeline.v rtl/core/IF_ID.v \
//       rtl/core/execute.v rtl/core/wb.v
//   vvp tb_soc +EXPECT=hello +RX=AB
//   vvp tb_soc +EXPECT=RESULT +RX=i +RXHEX=image.hex
// =============================================================================
module tb_soc;
    localparam CPB = 16;                        // fast UART for simulation only
    reg clk = 0, reset_n = 0;
    always #5 clk = ~clk;                       // 100 MHz

    reg  rx_line = 1'b1;
    wire tx_line;
    wire [6:0] seg; wire dp; wire [7:0] an;
    wire [31:0] pc; wire exception, bus_error;

    // mini demo: the board's switches and buttons. +SW=hex sets the switches;
    // +BTNC=n presses the centre button once, n cycles after reset.
    reg  [15:0] sw = 16'h0;
    reg  [4:0]  btn = 5'h0;
    wire [13:0] led;
    integer btnc_at;
    initial begin
        if (!$value$plusargs("SW=%h", sw)) sw = 16'h0;
        if ($value$plusargs("BTNC=%d", btnc_at)) begin
            wait (reset_n); repeat (btnc_at) @(posedge clk);
            btn[0] = 1; repeat (64) @(posedge clk); btn[0] = 0;
        end
    end

    soc #(.CLKS_PER_BIT(CPB), .REFRESH_BITS(2), .DEBOUNCE_BITS(3)) dut (
        .clk(clk), .reset_n(reset_n), .uart_rx(rx_line), .uart_tx(tx_line),
        .seg(seg), .dp(dp), .an(an), .sw(sw), .btn(btn), .led(led),
        .pc(pc), .exception(exception), .bus_error(bus_error));

    // ---------------- laptop side: receive ----------------
    reg [8*256-1:0] got = 0;                    // everything received, as a string
    integer nrx = 0, k;
    reg [7:0] b;
    initial forever begin
        @(negedge tx_line);                     // start bit
        repeat (CPB/2) @(posedge clk);
        for (k = 0; k < 8; k = k + 1) begin
            repeat (CPB) @(posedge clk);
            b[k] = tx_line;
        end
        repeat (CPB) @(posedge clk);            // stop bit
        got = {got[8*255-1:0], b};
        nrx = nrx + 1;
        if (b == 8'h0A)      $write("\\n\n");
        else if (b == 8'h0D) $write("\\r");
        else                 $write("%c", b);
    end

    // ---------------- laptop side: send ----------------
    task send_byte(input [7:0] c);
        integer j;
        begin
            rx_line = 0; repeat (CPB) @(posedge clk);                   // start
            for (j = 0; j < 8; j = j + 1) begin rx_line = c[j]; repeat (CPB) @(posedge clk); end
            rx_line = 1; repeat (CPB) @(posedge clk);                   // stop
            repeat (4*CPB) @(posedge clk);                             // idle gap
        end
    endtask

    // does `got` end with / contain the string s?
    function contains(input [8*256-1:0] hay, input [8*64-1:0] s, input integer slen);
        integer p;
        begin
            contains = 0;
            for (p = 0; p + slen <= 256; p = p + 1)
                if (((hay >> (8*p)) & ((256'h1 << (8*slen)) - 1)) == (s & ((256'h1 << (8*slen)) - 1)))
                    contains = 1;
        end
    endfunction

    reg [8*64-1:0] expect_s, rx_s;
    reg [8*256-1:0] rxhex_name;
    reg [7:0] rxfile [0:4095];
    integer rxfile_len, fd;
    integer cyc = 0;                            // cycles since reset (until EXPECT appeared)
    always @(posedge clk) if (reset_n) cyc = cyc + 1;
    integer exp_len, rx_len, i, max_cycles;
    initial begin
        if (!$value$plusargs("EXPECT=%s", expect_s)) expect_s = "hello";
        if (!$value$plusargs("RX=%s", rx_s)) rx_s = 0;
        if (!$value$plusargs("CYCLES=%d", max_cycles)) max_cycles = 3000000;
        rxfile_len = 0;
        if ($value$plusargs("RXHEX=%s", rxhex_name)) begin
            fd = $fopen(rxhex_name, "r");
            if (fd == 0) begin $display("FAIL: cannot open %0s", rxhex_name); $finish; end
            while (rxfile_len < 4096 && $fscanf(fd, "%h", rxfile[rxfile_len]) == 1)
                rxfile_len = rxfile_len + 1;
            $fclose(fd);
            $display("RXHEX: %0d bytes to send", rxfile_len);
        end
        exp_len = 0; while (exp_len < 64 && (expect_s >> (8*exp_len)) != 0) exp_len = exp_len + 1;
        rx_len  = 0; while (rx_len  < 64 && (rx_s     >> (8*rx_len))  != 0) rx_len  = rx_len  + 1;

        $dumpfile("tb_soc.vcd"); $dumpvars(1, tb_soc);
        repeat (3) @(posedge clk); reset_n = 1;

        // if there is text to type, wait for the program's first line first
        if (rx_len > 0 || rxfile_len > 0) begin
            wait (nrx > 0 && got[7:0] == 8'h0A);
            for (i = rx_len - 1; i >= 0; i = i - 1) send_byte(rx_s >> (8*i));
            for (i = 0; i < rxfile_len; i = i + 1) send_byte(rxfile[i]);
        end
        // then wait until EXPECT has been received (the watchdog ends a hang)
        while (!contains(got, expect_s, exp_len)) repeat (100) @(posedge clk);
        $display("");
        $display("cycles from reset to \"%0s\": about %0d (UART at %0d clocks/bit in this simulation)", expect_s, cyc, CPB);
        repeat (40*CPB) @(posedge clk);
        $display("");
        $display("7-seg VALUE = %h, LEDs = %b, pc = %h, exception = %0d, bus_error = %0d, bytes received = %0d",
                 dut.SEG.value, led, pc, exception, bus_error, nrx);
        if (contains(got, expect_s, exp_len) && !exception && !bus_error)
            $display("PASS: program printed \"%0s\"", expect_s);
        else
            $display("FAIL: expected \"%0s\" on the UART", expect_s);
        $finish;
    end

    initial begin                                // watchdog
        #1;
        wait (reset_n);
        repeat (max_cycles) @(posedge clk);
        $display("\nTIMEOUT after %0d cycles: pc = %h, bytes received = %0d", max_cycles, pc, nrx);
        $display("FAIL");
        $finish;
    end
endmodule
