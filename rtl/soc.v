`timescale 1ns/1ps
// =============================================================================
// soc.v - the whole NeuroRV system minus the board pins:
//
//        +--------+  inst bus   +-----------+
//        |  pipe  |------------>| instr_mem | 16 KB
//        | (core) |             +-----------+
//        |        |  data bus   +-------------+   +-----------+
//        |        |------------>| mmio_decoder|-->| data_mem  | 64 KB  0x0000_xxxx
//        |        |             |  (rd + wr)  |-->| uart      |        0x9000_xxxx
//        |        |<---- mux ---|             |-->| seven_seg |        0xA000_xxxx
//        +--------+             +-------------+   +-----------+
//
// Read path: the core puts the load address out in EX. The decoder picks the
// device, the device registers its data on the clock edge, and rsel_q (the
// device choice, registered on the same edge) steers the mux in WB.
// Write path: the core drives the store in WB; the decoder on the write
// address enables exactly one device.
// Week 2, Vidhathri. Simulated with tb/tb_soc.v.
// =============================================================================
module soc #(
    parameter CLKS_PER_BIT = 868,                 // UART: clock / 115200
    parameter REFRESH_BITS = 17                   // 7-seg scan speed
) (
    input         clk,
    input         reset_n,
    input         uart_rx,
    output        uart_tx,
    output [6:0]  seg,
    output        dp,
    output [7:0]  an,
    output [31:0] pc,
    output        exception,
    output reg    bus_error                       // sticky: a load/store hit no device
);
    // ---------------- core ----------------
    wire [31:0] imem_addr, imem_data;
    wire [31:0] d_raddr, d_waddr, d_wdata, d_rdata;
    wire [3:0]  d_wstrb;
    wire        d_re, d_we;
    wire        imem_en;                          // week 3: 0 while the core's EX is busy

    pipe core (
        .clk(clk), .reset(reset_n), .stall(1'b0), .exception(exception), .pc_out(pc),
        .inst_mem_is_valid(1'b1), .inst_mem_read_data(imem_data), .inst_mem_address(imem_addr),
        .inst_mem_en(imem_en),
        .dmem_read_data_temp(d_rdata), .dmem_write_valid(1'b1), .dmem_read_valid(1'b1),
        .dmem_read_ready(d_re), .dmem_read_address(d_raddr),
        .dmem_write_ready(d_we), .dmem_write_address(d_waddr),
        .dmem_write_data(d_wdata), .dmem_write_byte(d_wstrb));

    instr_mem IMEM (.clk(clk), .en(imem_en), .pc(imem_addr), .instr(imem_data));

    // ---------------- address decode ----------------
    wire r_dmem, r_uart, r_seg, r_bad;            // for the load in EX
    wire w_dmem, w_uart, w_seg, w_bad;            // for the store in WB
    mmio_decoder rdec (.addr(d_raddr), .sel_dmem(r_dmem), .sel_uart(r_uart), .sel_seg(r_seg), .bad_addr(r_bad));
    mmio_decoder wdec (.addr(d_waddr), .sel_dmem(w_dmem), .sel_uart(w_uart), .sel_seg(w_seg), .bad_addr(w_bad));

    // ---------------- devices ----------------
    wire [31:0] dmem_rdata, uart_rdata;
    data_mem DMEM (.clk(clk), .re(d_re && r_dmem), .raddr(d_raddr), .rdata(dmem_rdata),
                   .we(d_we && w_dmem), .waddr(d_waddr), .wdata(d_wdata), .wstrb(d_wstrb));

    uart_peripheral #(.CLKS_PER_BIT(CLKS_PER_BIT)) UART (
        .clk(clk), .reset_n(reset_n),
        .wr_en(d_we && w_uart), .wr_offset(d_waddr[3:0]), .wr_data(d_wdata[7:0]),
        .rd_en(d_re && r_uart), .rd_offset(d_raddr[3:0]), .rd_data(uart_rdata),
        .rx(uart_rx), .tx(uart_tx));

    seven_seg_peripheral #(.REFRESH_BITS(REFRESH_BITS)) SEG (
        .clk(clk), .reset_n(reset_n), .wr_en(d_we && w_seg), .wr_data(d_wdata), .wr_strb(d_wstrb),
        .seg(seg), .dp(dp), .an(an));

    // ---------------- read mux (in WB) ----------------
    // Which device answered the load that is now in WB. Only updated when a
    // load is issued, so it stays put while the BRAM output is being used.
    reg rsel_uart_q;
    always @(posedge clk or negedge reset_n)
        if (!reset_n)  rsel_uart_q <= 1'b0;
        else if (d_re) rsel_uart_q <= r_uart;

    assign d_rdata = rsel_uart_q ? uart_rdata : dmem_rdata;

    always @(posedge clk or negedge reset_n)
        if (!reset_n) bus_error <= 1'b0;
        else if ((d_re && r_bad) || (d_we && w_bad)) bus_error <= 1'b1;
endmodule
