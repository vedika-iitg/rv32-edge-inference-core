`timescale 1ns/1ps
// =============================================================================
// memory.v - instruction and data memories (course Lab 4A, enlarged for NeuroRV).
//
//   instr_mem  16 KB = 4,096 x 32-bit   (course: 4 KB)   loaded from imem.hex
//   data_mem   64 KB = 16,384 x 32-bit  (course: 4 KB)   loaded from dmem.hex
//
// Both are synchronous-read block RAMs: the address goes in on one clock edge
// and the data comes out after it, so a load's data arrives one stage later
// (in WB). On the Artix-7 a 36 Kb BRAM holds 1,024 x 32 bits, so IMEM uses 4
// BRAM36 and DMEM 16 BRAM36 (out of 135 on the XC7A100T). Check the real count
// in Vivado's utilisation report.
//
// Week 2, Vidhathri. Sizes and addresses: docs/memory_map.md.
// =============================================================================
module instr_mem #(
    parameter WORDS = 4096,                  // 16 KB
    parameter AW    = 12                     // log2(WORDS)
) (
    input  wire        clk,
    input  wire        en,                   // read enable (BRAM ENA); 1 for now,
                                             // week 3 uses it to hold the word while EX is busy
    input  wire [31:0] pc,
    output reg  [31:0] instr
);
    (* ram_style = "block" *)
    reg [31:0] imem [0:WORDS-1];
    initial $readmemh("imem.hex", imem);
    always @(posedge clk)
        if (en) instr <= imem[pc[AW+1:2]];
endmodule

module data_mem #(
    parameter WORDS = 16384,                 // 64 KB
    parameter AW    = 14
) (
    input             clk,
    input             re,
    input      [31:0] raddr,
    output     [31:0] rdata,
    input             we,
    input      [31:0] waddr,
    input      [31:0] wdata,
    input      [3:0]  wstrb                  // byte enables: sb/sh/sw write 1, 2 or 4 bytes
);
    (* ram_style = "block" *)
    reg [31:0] dmem [0:WORDS-1];
    wire [AW-1:0] rindex = raddr[AW+1:2];
    wire [AW-1:0] windex = waddr[AW+1:2];
    initial $readmemh("dmem.hex", dmem);

    // The BRAM itself: one write port with byte enables, one read port.
    // Written in the plain template form so Vivado maps it to RAMB36 blocks.
    reg [31:0] ram_q;
    always @(posedge clk) begin
        if (we) begin
            if (wstrb[0]) dmem[windex][7:0]   <= wdata[7:0];
            if (wstrb[1]) dmem[windex][15:8]  <= wdata[15:8];
            if (wstrb[2]) dmem[windex][23:16] <= wdata[23:16];
            if (wstrb[3]) dmem[windex][31:24] <= wdata[31:24];
        end
        if (re)
            ram_q <= dmem[rindex];
    end

    // Same-cycle store (in WB) and load (in EX) to the same word: the load must
    // see the new bytes. The course memory.v did this inside the RAM block,
    // which Yosys could not map to a block RAM at all (and Vivado may build it
    // from LUTs). Week 2 change: the RAM stays plain, and the bypass is done
    // outside it: remember which bytes were being written, then patch them in.
    reg [3:0]  fwd_mask;
    reg [31:0] fwd_data;
    always @(posedge clk) begin
        if (re) begin
            fwd_mask <= (we && rindex == windex) ? wstrb : 4'b0000;
            fwd_data <= wdata;
        end
    end
    assign rdata = { fwd_mask[3] ? fwd_data[31:24] : ram_q[31:24],
                     fwd_mask[2] ? fwd_data[23:16] : ram_q[23:16],
                     fwd_mask[1] ? fwd_data[15:8]  : ram_q[15:8],
                     fwd_mask[0] ? fwd_data[7:0]   : ram_q[7:0] };
endmodule
