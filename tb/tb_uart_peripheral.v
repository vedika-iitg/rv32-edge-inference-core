`timescale 1ns/1ps
// Self-checking unit testbench for rtl/uart_peripheral.v (register map of
// docs/memory_map.md and sw/include/mmio.h: +0 TXDATA, +4 STATUS, +8 RXDATA).
// Adapted on 17 Oct from the team's 16 Oct draft testbench to the kit's ports
// (the soc.v decoder supplies wr_en/rd_en already qualified by the UART page).
// Uses Hasini's uart_tx / uart_rx at 16 clocks per bit so it runs fast.
//   iverilog -o tb_uart tb/tb_uart_peripheral.v rtl/uart_peripheral.v \
//            rtl/uart_tx.v rtl/uart_rx.v && vvp tb_uart
module tb_uart_peripheral;
    localparam CPB = 16;
    reg clk = 0, reset_n = 0;
    always #5 clk = ~clk;

    reg         sel_uart = 0, wr_en = 0, rd_en = 0;
    reg  [3:0]  addr = 0;
    reg         both = 0;           // store to TXDATA and load of STATUS in the SAME cycle
    reg  [31:0] wr_data = 0;
    wire [31:0] rd_data;
    wire        tx_line;
    reg         rx_line = 1'b1;

    uart_peripheral #(.CLKS_PER_BIT(CPB)) dut (.clk(clk), .reset_n(reset_n),
        .wr_en(sel_uart && wr_en), .wr_offset(both ? 4'h0 : addr), .wr_data(wr_data[7:0]),
        .rd_en(sel_uart && rd_en), .rd_offset(addr), .rd_data(rd_data),
        .rx(rx_line), .tx(tx_line));

    // the "laptop" side: receive what the board sends
    wire mon_valid; wire [7:0] mon_data;
    uart_rx #(.CLKS_PER_BIT(CPB)) mon (.clk(clk), .rst(1'b0), .rx(tx_line), .valid(mon_valid), .data(mon_data));
    reg [7:0] got = 0; reg got_any = 0;
    always @(posedge clk) if (mon_valid) begin got <= mon_data; got_any <= 1; end

    integer errors = 0;
    reg [31:0] r;

    // a load: address in this cycle, data available after the clock edge
    task cpu_read(input [3:0] off, output [31:0] value);
        begin
            sel_uart = 1; rd_en = 1; wr_en = 0; addr = off;
            @(posedge clk); #1;
            value = rd_data;               // registered read, like the data BRAM
            sel_uart = 0; rd_en = 0;
        end
    endtask
    task cpu_write(input [3:0] off, input [7:0] b);
        begin
            sel_uart = 1; wr_en = 1; addr = off; wr_data = b;
            @(posedge clk); #1;
            sel_uart = 0; wr_en = 0;
        end
    endtask
    task laptop_send(input [7:0] b);
        integer k;
        begin
            rx_line = 0; repeat (CPB) @(posedge clk);
            for (k = 0; k < 8; k = k + 1) begin rx_line = b[k]; repeat (CPB) @(posedge clk); end
            rx_line = 1; repeat (CPB) @(posedge clk);
        end
    endtask
    task check(input cond, input [8*64-1:0] what);
        begin
            if (!cond) begin errors = errors + 1; $display("FAIL: %0s (value %h)", what, r); end
        end
    endtask

    initial begin
        repeat (3) @(posedge clk); reset_n = 1; repeat (2) @(posedge clk); #1;

        cpu_read(4'h4, r);  check(r[1:0] == 2'b01, "STATUS after reset = tx_ready only");

        // ---- transmit
        cpu_write(4'h0, "A");
        cpu_read(4'h4, r);  check(r[0] == 1'b0, "tx_ready drops right after a write");
        repeat (12*CPB) @(posedge clk); #1;
        check(got_any && got == "A", "laptop received 'A'");
        cpu_read(4'h4, r);  check(r[0] == 1'b1, "tx_ready back after the byte");

        // ---- the core can do a store (in WB) and a load (in EX) in the same
        // cycle: a STATUS read in the cycle of a TXDATA write must NOT say ready
        sel_uart = 1; both = 1; wr_en = 1; rd_en = 1; addr = 4'h4; wr_data = "B";
        @(posedge clk); #1; r = rd_data;
        sel_uart = 0; both = 0; wr_en = 0; rd_en = 0;
        check(r[0] == 1'b0, "tx_ready is 0 when read in the same cycle as a write");
        repeat (12*CPB) @(posedge clk); #1;
        check(got == "B", "laptop received 'B'");

        // ---- receive
        laptop_send(8'h5A); repeat (4) @(posedge clk); #1;
        cpu_read(4'h4, r);  check(r[1] == 1'b1, "rx_valid set after a byte arrives");
        cpu_read(4'h8, r);  check(r[7:0] == 8'h5A, "RXDATA (+0x8) returns the byte, as mmio.h reads it");
        cpu_read(4'h4, r);  check(r[1] == 1'b0, "reading RXDATA clears rx_valid");

        // ---- the flag must not clear unless the CPU really loads RXDATA
        laptop_send(8'h33); repeat (4) @(posedge clk); #1;
        sel_uart = 1; addr = 4'h0; wr_en = 0; rd_en = 0;    // address on the UART page, no load
        repeat (3) @(posedge clk); #1; sel_uart = 0;
        cpu_read(4'h4, r);  check(r[1] == 1'b1, "rx_valid survives cycles with no load");

        // ---- overrun: a second byte before the first is read sets STATUS bit 2
        laptop_send(8'h44); repeat (4) @(posedge clk); #1;
        cpu_read(4'h4, r);  check(r[2] == 1'b1, "rx_overrun set when a byte arrives unread");
        cpu_read(4'h8, r);  check(r[7:0] == 8'h44, "RXDATA holds the newest byte");

        if (errors == 0) $display("PASS: UART peripheral (TX, RX, STATUS, RXDATA at +0x8)");
        else             $display("FAILED: %0d checks", errors);
        $finish;
    end
endmodule
