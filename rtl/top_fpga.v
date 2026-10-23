`timescale 1ns/1ps
// =============================================================================
// top_fpga.v - Nexys A7 top level for NeuroRV (pins in constraints/nexys_a7.xdc).
//
//   CPU RESET button (C12)  resets the core (active low, synchronised here)
//   USB-UART  C4 in / D4 out  115200 8N1 to the laptop (tools/uart_listen.py)
//   7-segment               whatever the program writes to 0xA000_0000
//   LED[15]                 exception (illegal instruction / misaligned fetch)
//   LED[14]                 bus error (load/store to an unmapped address)
//   LED[13:0]               what the program writes to 0xB000_0000 (mini demo:
//                           the confidence bar); with SW15 up, PC bits 15:2 as
//                           before (word address; "frozen" = program spinning)
//   SW15..SW0, BTNC/U/L/R/D read by the program at 0xB000_0004 / 0x8 / 0xC
//                           (rtl/board_io.v)
//
// Clock: 50 MHz from an MMCM. At 100 MHz Vivado reported WNS = -2.023 ns
// (165 failing endpoints, 18 Oct), so the critical path is about 12 ns and
// 100 MHz cannot work; 50 MHz (20 ns) leaves about 8 ns of margin.
// MMCM: VCO = 100 MHz x 10 = 1000 MHz (Artix-7 range 600-1200), / 20 = 50 MHz.
// Vivado derives the 50 MHz clock constraint from the MMCM by itself, so the
// .xdc keeps its 100 MHz create_clock on the clk pin.
// Week 2, Vidhathri.
// =============================================================================
module top_fpga #(
    parameter CLK_HZ = 50_000_000,     // core clock after the MMCM
    parameter BAUD   = 115_200
) (
    input         clk,                 // 100 MHz, pin E3
    input         cpu_resetn,          // red CPU RESET button, 0 when pressed
    input         uart_rx_in,          // from the PC (C4)
    output        uart_tx_out,         // to the PC   (D4)
    output [6:0]  seg,                 // CA..CG, active low
    output        dp,
    output [7:0]  an,
    output [15:0] led,
    input  [15:0] sw,                  // mini demo: slide switches
    input         btnc, btnu, btnl, btnr, btnd   // push buttons, 1 when pressed
);
    // 100 MHz -> 50 MHz
    wire clk_fb, clk_fb_buf, clk50_unbuf, clk50, locked;
    MMCME2_BASE #(
        .CLKIN1_PERIOD   (10.0),       // 100 MHz in
        .CLKFBOUT_MULT_F (10.0),       // VCO 1000 MHz
        .DIVCLK_DIVIDE   (1),
        .CLKOUT0_DIVIDE_F(20.0)        // 50 MHz out
    ) u_mmcm (
        .CLKIN1(clk), .CLKFBIN(clk_fb_buf), .CLKFBOUT(clk_fb),
        .CLKOUT0(clk50_unbuf), .LOCKED(locked),
        .RST(1'b0), .PWRDWN(1'b0),
        .CLKFBOUTB(), .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(), .CLKOUT2(),
        .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6()
    );
    BUFG u_bufg_fb  (.I(clk_fb),      .O(clk_fb_buf));
    BUFG u_bufg_clk (.I(clk50_unbuf), .O(clk50));

    // Reset: assert immediately, release synchronously (2 flip-flops), so every
    // flip-flop leaves reset on the same clock edge. Also held until the MMCM
    // has locked, so the core never runs on an unstable clock.
    wire       rst_in_n = cpu_resetn & locked;
    reg  [1:0] rst_sync = 2'b00;
    always @(posedge clk50 or negedge rst_in_n)
        if (!rst_in_n) rst_sync <= 2'b00;
        else           rst_sync <= {rst_sync[0], 1'b1};
    wire reset_n = rst_sync[1];

    wire [31:0] pc;
    wire        exception, bus_error;
    wire [13:0] io_led;

    // CLKS_PER_BIT = 50,000,000 / 115,200 = 434 (0.01% baud error)
    // REFRESH_BITS 16: 2^16 / 50 MHz = 1.3 ms per digit, the same as before
    soc #(.CLKS_PER_BIT(CLK_HZ / BAUD), .REFRESH_BITS(16)) u_soc (
        .clk(clk50), .reset_n(reset_n),
        .uart_rx(uart_rx_in), .uart_tx(uart_tx_out),
        .seg(seg), .dp(dp), .an(an),
        .sw(sw), .btn({btnu, btnd, btnl, btnr, btnc}), .led(io_led),
        .pc(pc), .exception(exception), .bus_error(bus_error));

    // SW15 is read straight from the pin: it only picks what the LEDs show
    assign led = {exception, bus_error, sw[15] ? pc[15:2] : io_led};
endmodule
