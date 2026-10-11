// Course memory.v (instr_mem, data_mem) with TODOs filled in.
// [NeuroRV] instr_mem gets a read enable (BRAM ENA) so the fetched word is held
// while EX is busy; without it the IF/ID word would be overwritten during a stall.
module instr_mem (
    input  wire        clk,
    input  wire        en,            // [NeuroRV]
    input  wire [31:0] pc,
    output reg  [31:0] instr
);
    (* ram_style = "block" *)
    reg [31:0] imem [0:1023];
    initial $readmemh("imem.hex", imem);
    always @(posedge clk)
        if (en) instr <= imem[pc[11:2]];
endmodule

module data_mem (
    input             clk,
    input             re,
    input      [31:0] raddr,
    output reg [31:0] rdata,
    input             we,
    input      [31:0] waddr,
    input      [31:0] wdata,
    input      [3:0]  wstrb
);
    (* ram_style = "block" *)
    reg [31:0] dmem [0:1023];
    wire [9:0] rindex = raddr[11:2];
    wire [9:0] windex = waddr[11:2];
    initial $readmemh("dmem.hex", dmem);
    always @(posedge clk) begin
        if (we) begin
            if (wstrb[0]) dmem[windex][7:0]   <= wdata[7:0];
            if (wstrb[1]) dmem[windex][15:8]  <= wdata[15:8];
            if (wstrb[2]) dmem[windex][23:16] <= wdata[23:16];
            if (wstrb[3]) dmem[windex][31:24] <= wdata[31:24];
        end
        if (re) begin
            if (we && (rindex == windex)) begin
                rdata[7:0]   <= wstrb[0] ? wdata[7:0]   : dmem[rindex][7:0];
                rdata[15:8]  <= wstrb[1] ? wdata[15:8]  : dmem[rindex][15:8];
                rdata[23:16] <= wstrb[2] ? wdata[23:16] : dmem[rindex][23:16];
                rdata[31:24] <= wstrb[3] ? wdata[31:24] : dmem[rindex][31:24];
            end
            else
                rdata <= dmem[rindex];
        end
    end
endmodule
