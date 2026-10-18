// UART receiver: 8N1. 'valid' is high for ONE clock when 'data' holds a new byte.
module uart_rx #(parameter CLKS_PER_BIT = 868) (
    input  wire       clk,
    input  wire       rst,
    input  wire       rx,          // serial line from the PC
    output reg        valid = 1'b0,
    output reg  [7:0] data  = 8'd0
);
    localparam IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;
    reg [1:0]  state   = IDLE;
    reg [15:0] cnt     = 16'd0;
    reg [2:0]  bit_idx = 3'd0;
    reg r1 = 1'b1, r2 = 1'b1;     // 2-flop synchroniser (rx is asynchronous)

    always @(posedge clk) begin
        r1 <= rx;
        r2 <= r1;
        valid <= 1'b0;
        if (rst) begin
            state <= IDLE; cnt <= 0; bit_idx <= 0;
        end else begin
            case (state)
                IDLE: begin
                    cnt <= 0; bit_idx <= 0;
                    if (r2 == 1'b0) state <= START;       // falling edge = start bit
                end
                START: begin                              // check the middle of the start bit
                    if (cnt == (CLKS_PER_BIT-1)/2) begin
                        cnt <= 0;
                        if (r2 == 1'b0) state <= DATA;
                        else            state <= IDLE;    // false start
                    end else cnt <= cnt + 1;
                end
                DATA: begin                               // sample in the middle of each bit
                    if (cnt == CLKS_PER_BIT-1) begin
                        cnt <= 0;
                        data[bit_idx] <= r2;
                        if (bit_idx == 3'd7) state <= STOP;
                        else bit_idx <= bit_idx + 1;
                    end else cnt <= cnt + 1;
                end
                STOP: begin
                    if (cnt == CLKS_PER_BIT-1) begin
                        cnt <= 0; valid <= 1'b1; state <= IDLE;
                    end else cnt <= cnt + 1;
                end
            endcase
        end
    end
endmodule
