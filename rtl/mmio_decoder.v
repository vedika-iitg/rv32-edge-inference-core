`timescale 1ns/1ps

module mmio_decoder (
    input  [31:0] addr,
    input         mem_req,
    output reg    sel_sram,
    output reg    sel_neuro_cfg,
    output reg    sel_hw_loop,
    output reg    sel_uart,
    output reg    sel_7seg,
    output reg    decode_error
);

    localparam SRAM_BASE   = 16'h0000;
    localparam PERIPH_BASE = 16'h8000;
    localparam UART_BASE   = 16'h9000;
    localparam SEGS_BASE   = 16'hA000;

    always @(*) begin
        sel_sram      = 1'b0;
        sel_neuro_cfg = 1'b0;
        sel_hw_loop   = 1'b0;
        sel_uart      = 1'b0;
        sel_7seg      = 1'b0;
        decode_error  = 1'b0;

        if (mem_req) begin
            case (addr[31:16])
                SRAM_BASE:   sel_sram      = 1'b1;
                PERIPH_BASE: begin
                    case (addr[15:4])
                        12'h000: sel_neuro_cfg = 1'b1;
                        12'h001: sel_hw_loop   = 1'b1;
                        default: decode_error  = 1'b1;
                    endcase
                end
                UART_BASE:   sel_uart      = 1'b1;
                SEGS_BASE:   sel_7seg      = 1'b1;
                default:     decode_error  = 1'b1;
            endcase
        end
    end
endmodule