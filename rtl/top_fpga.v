`timescale 1ns/1ps
// =============================================================================
// top_fpga.v - Nexys A7 top level for NeuroRV (pins in constraints/nexys_a7.xdc).
//
//   CPU RESET button (C12)  resets the core (active low, synchronised here)
//   USB-UART  C4 in / D4 out  115200 8N1 to the laptop (tools/uart_listen.py)
//   7-segment               whatever the program writes to 0xA000_0000
//   LED[15]                 exception (illegal instruction / misaligned fetch)
//   LED[14]                 bus error (load/store to an unmapped address)
//   LED[13:0]               PC bits 15:2 (word address; "frozen" = program spinning)
//
// Clock: the board's 100 MHz drives the core directly. If Vivado's timing report
// shows negative WNS, follow "50 MHz fallback" in week2 GUIDE.md: a Clocking
// Wizard makes 50 MHz and CLK_HZ below must be changed to 50_000_000.
// Week 2, Vidhathri.
// =============================================================================
module top_fpga #(
    parameter CLK_HZ = 100_000_000,
    parameter BAUD   = 115_200
) (
    input         clk,                 // 100 MHz, pin E3
    input         cpu_resetn,          // red CPU RESET button, 0 when pressed
    input         uart_rx_in,          // from the PC (C4)
    output        uart_tx_out,         // to the PC   (D4)
    output [6:0]  seg,                 // CA..CG, active low
    output        dp,
    output [7:0]  an,
    output [15:0] led
);
    // Reset: assert immediately, release synchronously (2 flip-flops), so every
    // flip-flop leaves reset on the same clock edge.
    reg [1:0] rst_sync = 2'b00;
    always @(posedge clk or negedge cpu_resetn)
        if (!cpu_resetn) rst_sync <= 2'b00;
        else             rst_sync <= {rst_sync[0], 1'b1};
    wire reset_n = rst_sync[1];

    wire [31:0] pc;
    wire        exception, bus_error;

    soc #(.CLKS_PER_BIT(CLK_HZ / BAUD), .REFRESH_BITS(17)) u_soc (
        .clk(clk), .reset_n(reset_n),
        .uart_rx(uart_rx_in), .uart_tx(uart_tx_out),
        .seg(seg), .dp(dp), .an(an),
        .pc(pc), .exception(exception), .bus_error(bus_error));

    assign led = {exception, bus_error, pc[15:2]};
endmodule
