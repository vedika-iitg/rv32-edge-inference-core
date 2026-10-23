`timescale 1ns/1ps
// =============================================================================
// mmio_decoder.v - which device does a data address belong to?
// Decodes addr[31:16] (docs/memory_map.md). Purely combinational.
//
//   0x0000_xxxx  DMEM (64 KB)      0x9000_xxxx  UART      0xA000_xxxx  7-segment
//   0xB000_xxxx  board I/O (LEDs, switches, buttons; mini demo)
//   anything else (incl. 0x8000_xxxx, reserved): no device -> bad_addr
//
// soc.v uses one copy for the READ address (in EX) and one for the WRITE
// address (in WB), because a load and a store can be in flight in the same cycle.
// Week 2, Vidhathri (replaces the draft, which had no read side and no 7-seg).
// =============================================================================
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
