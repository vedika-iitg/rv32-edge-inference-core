`timescale 1ns/1ps
// =============================================================================
// uart_peripheral.v - memory-mapped UART at 0x9000_0000 (docs/memory_map.md).
// Wraps Hasini's uart_tx / uart_rx (Milestone 1) with three registers:
//
//   +0x0 TXDATA  W  byte to send. Ignored if tx_ready = 0, so poll STATUS first
//   +0x4 STATUS  R  bit 0 tx_ready, bit 1 rx_valid, bit 2 rx_overrun (sticky)
//   +0x8 RXDATA  R  last received byte; reading it clears rx_valid
//
// Timing (same as the data BRAM, so the core cannot tell the difference):
//   - reads: address in EX, data registered on the clock edge, used in WB
//   - writes: happen in WB (that is when the core drives dmem_write_*)
// Week 2, Vidhathri.
// =============================================================================
module uart_peripheral #(
    parameter CLKS_PER_BIT = 868                  // 100 MHz / 115200
) (
    input             clk,
    input             reset_n,
    // write side (WB stage)
    input             wr_en,                      // store to the UART page
    input      [3:0]  wr_offset,                  // addr[3:0]
    input      [7:0]  wr_data,
    // read side (EX stage)
    input             rd_en,                      // load from the UART page
    input      [3:0]  rd_offset,
    output reg [31:0] rd_data,                    // valid in the next cycle (WB)
    // pins
    input             rx,
    output            tx
);
    wire rst = !reset_n;

    // ---------------- transmit ----------------
    wire tx_busy;
    wire tx_write = wr_en && (wr_offset == 4'h0);
    // tx_ready also drops in the cycle of the write itself: uart_tx only
    // reports busy one cycle later, and a STATUS read in that same cycle
    // must not see "ready" (it would lose the next byte).
    wire tx_ready = !tx_busy && !tx_write;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst(rst), .start(tx_write && !tx_busy), .data(wr_data),
        .tx(tx), .busy(tx_busy));

    // ---------------- receive: one-byte buffer ----------------
    wire       rx_strobe;
    wire [7:0] rx_byte;
    reg  [7:0] rx_buf;
    reg        rx_valid, rx_overrun;
    wire       rx_pop = rd_en && (rd_offset == 4'h8);

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst(rst), .rx(rx), .valid(rx_strobe), .data(rx_byte));

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            rx_buf <= 8'h0; rx_valid <= 1'b0; rx_overrun <= 1'b0;
        end else begin
            if (rx_strobe) begin                  // a new byte wins over a pop in the same cycle
                rx_buf     <= rx_byte;
                rx_valid   <= 1'b1;
                if (rx_valid && !rx_pop) rx_overrun <= 1'b1;   // old byte never read
            end else if (rx_pop)
                rx_valid <= 1'b0;
        end
    end

    // ---------------- read mux, registered like a BRAM ----------------
    always @(posedge clk) begin
        if (rd_en) begin
            case (rd_offset)
                4'h4:    rd_data <= {29'h0, rx_overrun, rx_valid, tx_ready};
                4'h8:    rd_data <= {24'h0, rx_buf};
                default: rd_data <= 32'h0;
            endcase
        end
    end
endmodule
