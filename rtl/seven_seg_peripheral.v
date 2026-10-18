`timescale 1ns/1ps
// =============================================================================
// seven_seg_peripheral.v - 8-digit hex display at 0xA000_0000.
//   +0x0 VALUE  W  8 hex digits; digit 0 (rightmost) = bits 3:0
//
// The Nexys A7 has 8 common-anode digits that share one set of segment wires
// (CA..CG, DP), all ACTIVE LOW. Only one digit is lit at a time; we switch digit
// every 2^REFRESH_BITS clocks (2^17 / 100 MHz = 1.3 ms, so 8 digits refresh at
// about 95 Hz, faster than the eye sees flicker). The draft scanned 4 digits at
// about 24 Hz, which flickers.
// Week 2, Vidhathri.
// =============================================================================
module seven_seg_peripheral #(
    parameter REFRESH_BITS = 17                   // use a small value in simulation
) (
    input             clk,
    input             reset_n,
    input             wr_en,                      // store to the 7-seg page (WB stage)
    input      [31:0] wr_data,
    input      [3:0]  wr_strb,
    output reg [6:0]  seg,                        // {CG,CF,CE,CD,CC,CB,CA}, active low
    output            dp,                         // decimal point, active low (off)
    output reg [7:0]  an                          // digit enables, active low
);
    reg [31:0] value;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) value <= 32'h0;
        else if (wr_en) begin                     // byte enables, so sb/sh/sw all work
            if (wr_strb[0]) value[7:0]   <= wr_data[7:0];
            if (wr_strb[1]) value[15:8]  <= wr_data[15:8];
            if (wr_strb[2]) value[23:16] <= wr_data[23:16];
            if (wr_strb[3]) value[31:24] <= wr_data[31:24];
        end
    end

    reg [REFRESH_BITS+2:0] scan;
    always @(posedge clk or negedge reset_n)
        if (!reset_n) scan <= 0; else scan <= scan + 1'b1;
    wire [2:0] digit = scan[REFRESH_BITS+2:REFRESH_BITS];
    wire [3:0] nib   = value >> (digit * 4);

    always @(*) begin
        an = ~(8'b1 << digit);
        case (nib)                                //  gfedcba (1 = segment on)
            4'h0: seg = ~7'b0111111;  4'h1: seg = ~7'b0000110;
            4'h2: seg = ~7'b1011011;  4'h3: seg = ~7'b1001111;
            4'h4: seg = ~7'b1100110;  4'h5: seg = ~7'b1101101;
            4'h6: seg = ~7'b1111101;  4'h7: seg = ~7'b0000111;
            4'h8: seg = ~7'b1111111;  4'h9: seg = ~7'b1101111;
            4'hA: seg = ~7'b1110111;  4'hB: seg = ~7'b1111100;
            4'hC: seg = ~7'b0111001;  4'hD: seg = ~7'b1011110;
            4'hE: seg = ~7'b1111001;  default: seg = ~7'b1110001;   // F
        endcase
    end
    assign dp = 1'b1;
endmodule
