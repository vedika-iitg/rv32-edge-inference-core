`timescale 1ns/1ps

module top_fpga (
    input        clk_100mhz,    // Board master clock
    input        btn_reset_n,   // Active-low push button reset
    output       uart_tx_pin,   // Serial TX to FTDI / USB-UART
    output [6:0] seg_out,       // 7-Segment cathode segments (A-G)
    output [3:0] anode_out      // 7-Segment digit select anodes
);

    wire clk_core;
    
    // Simple clock divider / PLL placeholder for core clock
    reg [3:0] clk_div = 4'h0;
    always @(posedge clk_100mhz or negedge btn_reset_n) begin
        if (!btn_reset_n) clk_div <= 4'h0;
        else              clk_div <= clk_div + 4'h1;
    end
    assign clk_core = clk_div[1]; // Reduced clock for testing/sim

    wire [31:0] inst_mem_addr, inst_mem_data;
    wire [31:0] dmem_addr, dmem_write_data, dmem_read_data;
    wire [3:0]  dmem_write_byte;
    wire        dmem_write_en, inst_ready;

    // Instantiate NeuroRV Top Pipeline
    pipe u_neurorv_pipe (
        .clk                 (clk_core),
        .reset_n             (btn_reset_n),
        .inst_mem_data_i     (inst_mem_data),
        .dmem_read_data_i    (dmem_read_data),
        .dmem_write_valid_i  (1'b1),
        .inst_mem_address_o  (inst_mem_addr),
        .inst_mem_is_ready_o (inst_ready),
        .dmem_addr_o         (dmem_addr),
        .dmem_write_data_o   (dmem_write_data),
        .dmem_write_byte_o   (dmem_write_byte),
        .dmem_write_en_o     (dmem_write_en),
        .uart_tx_pin         (uart_tx_pin),
        .seg_out             (seg_out),
        .anode_out           (anode_out)
    );

    // Example BRAM instantiations for Instruction and Data Memories can be connected here.

endmodule