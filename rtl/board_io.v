`timescale 1ns/1ps
// =============================================================================
// board_io.v - the Nexys A7 switches, buttons and LEDs as memory-mapped
// registers at 0xB000_0000 (docs/memory_map.md section 5). Mini demo.
//
//   +0x0  LED      R/W  bits 13:0 drive LED13..LED0 (LED15/14 stay exception
//                       and bus error, see top_fpga.v)
//   +0x4  SW       R    bits 15:0 = SW15..SW0, synchronised (2 flip-flops)
//   +0x8  BTN      R    bits 4:0 = {BTNU, BTND, BTNL, BTNR, BTNC}, debounced
//   +0xC  PRESSED  R/W  the same 5 bits, set when a button goes down and
//                       kept until software writes a 1 to that bit
//                       ("write 1 to clear"), so a program that is busy for
//                       a while still sees every press exactly once
//
// =============================================================================
module board_io #(
    parameter DEBOUNCE_BITS = 16                  // small value in simulation
) (
    input             clk,
    input             reset_n,
    input             wr_en,                      // store to the I/O page (WB)
    input      [3:0]  wr_offset,                  // addr[3:0]
    input      [31:0] wr_data,
    input             rd_en,                      // load from the I/O page (EX)
    input      [3:0]  rd_offset,
    output reg [31:0] rd_data,                    // valid in the next cycle (WB)
    input      [15:0] sw,                         // straight from the pins
    input      [4:0]  btn,
    output reg [13:0] led
);
    // ---------------- LEDs ----------------
    always @(posedge clk or negedge reset_n)
        if (!reset_n)                         led <= 14'h0;
        else if (wr_en && wr_offset == 4'h0)  led <= wr_data[13:0];

    // ---------------- inputs: 2-flip-flop synchronisers ----------------
    // The pins change at any time, not on our clock; two flip-flops in a row
    // make a metastable first stage settle before anything uses the value.
    reg [15:0] sw_m, sw_s;
    reg [4:0]  btn_m, btn_s;
    always @(posedge clk) begin
        sw_m  <= sw;  sw_s  <= sw_m;
        btn_m <= btn; btn_s <= btn_m;
    end

    // ---------------- buttons: slow sampling = debounce ----------------
    reg [DEBOUNCE_BITS-1:0] tick;
    reg [4:0] btn_db, pressed;
    wire      sample   = (tick == 0);
    wire      clr_press = wr_en && (wr_offset == 4'hC);
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            tick <= 0; btn_db <= 5'h0; pressed <= 5'h0;
        end else begin
            tick <= tick + 1'b1;
            if (sample) btn_db <= btn_s;
            // a new press wins over a clear in the same cycle
            pressed <= (pressed & ~(clr_press ? wr_data[4:0] : 5'h0))
                     | (sample ? (btn_s & ~btn_db) : 5'h0);
        end
    end

    // ---------------- read port ----------------
    always @(posedge clk) begin
        if (rd_en) begin
            case (rd_offset)
                4'h0:    rd_data <= {18'h0, led};
                4'h4:    rd_data <= {16'h0, sw_s};
                4'h8:    rd_data <= {27'h0, btn_db};
                4'hC:    rd_data <= {27'h0, pressed};
                default: rd_data <= 32'h0;
            endcase
        end
    end
endmodule
