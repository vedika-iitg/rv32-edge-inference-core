`timescale 1ns/1ps

module mmio_decoder (
    input  [31:0] addr,
    output        sel_dmem,
    output        sel_uart,
    output        sel_seg,
    output        sel_io,
    output        bad_addr
);
    wire [15:0] page = addr[31:16];
    assign sel_dmem = (page == 16'h0000);
    assign sel_uart = (page == 16'h9000);
    assign sel_seg  = (page == 16'hA000);
    assign sel_io   = (page == 16'hB000);
    assign bad_addr = !(sel_dmem || sel_uart || sel_seg || sel_io);
endmodule
