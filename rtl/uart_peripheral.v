`timescale 1ns/1ps

module uart_peripheral (
    input         clk,
    input         reset_n,
    input         sel_uart,
    input         wr_en,
    input  [31:0] wr_data,
    output reg    uart_tx_pin,
    output        uart_ready
);
    reg [3:0]  bit_counter;
    reg [9:0]  tx_shift_reg;
    reg        is_transmitting;
    
    localparam CLK_DIV = 16'd5208;
    reg [15:0] baud_counter;
    wire       baud_tick = (baud_counter == 16'd0);

    assign uart_ready = !is_transmitting;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            baud_counter <= 16'd0;
        else if (is_transmitting)
            baud_counter <= baud_tick ? CLK_DIV : baud_counter - 16'd1;
        else
            baud_counter <= 16'd0;
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            uart_tx_pin     <= 1'b1;
            is_transmitting <= 1'b0;
            bit_counter     <= 4'd0;
            tx_shift_reg    <= 10'h3FF;
        end else begin
            if (!is_transmitting && sel_uart && wr_en) begin
                tx_shift_reg    <= {1'b1, wr_data[7:0], 1'b0};
                is_transmitting <= 1'b1;
                bit_counter     <= 4'd10;
            end else if (is_transmitting && baud_tick) begin
                uart_tx_pin  <= tx_shift_reg[0];
                tx_shift_reg <= {1'b1, tx_shift_reg[9:1]};
                bit_counter  <= bit_counter - 4'd1;
                if (bit_counter == 4'd1)
                    is_transmitting <= 1'b0;
            end
        end
    end
endmodule