// Milestone 1 top level (Nexys A7): prints "hello" at power-up and when BTNC is
// pressed, and echoes every byte received from the laptop.
module top_uart #(parameter CLKS_PER_BIT = 868) (
    input  wire       clk,          // 100 MHz
    input  wire       cpu_resetn,   // red CPU RESET button (0 when pressed)
    input  wire       btnc,         // centre button: print hello again
    input  wire       uart_rx_in,   // from the PC  (board pin C4)
    output wire       uart_tx_out,  // to the PC    (board pin D4)
    output reg  [7:0] led = 8'd0    // shows the last received byte
);
    wire rst = ~cpu_resetn;

    // ---------------- UART blocks ----------------
    wire       rx_valid;
    wire [7:0] rx_data;
    reg        tx_start = 1'b0;
    reg  [7:0] tx_data  = 8'd0;
    wire       tx_busy;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (
        .clk(clk), .rst(rst), .rx(uart_rx_in), .valid(rx_valid), .data(rx_data));
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_tx (
        .clk(clk), .rst(rst), .start(tx_start), .data(tx_data), .tx(uart_tx_out), .busy(tx_busy));

    // ---------------- button debounce (about 10 ms) ----------------
    reg        b1 = 0, b2 = 0, b_clean = 0, b_prev = 0;
    reg [19:0] db_cnt = 0;
    always @(posedge clk) begin
        b1 <= btnc; b2 <= b1; b_prev <= b_clean;
        if (b2 != b_clean) begin
            db_cnt <= db_cnt + 1;
            if (db_cnt == 20'hFFFFF) begin b_clean <= b2; db_cnt <= 0; end
        end else db_cnt <= 0;
    end
    wire btn_press = b_clean & ~b_prev;

    // ---------------- message "hello\r\n" ----------------
    function [7:0] msg_char(input [2:0] i);
        case (i)
            3'd0: msg_char = "h";
            3'd1: msg_char = "e";
            3'd2: msg_char = "l";
            3'd3: msg_char = "l";
            3'd4: msg_char = "o";
            3'd5: msg_char = 8'h0D;   // carriage return
            default: msg_char = 8'h0A; // line feed
        endcase
    endfunction

    // ---------------- sender: hello first, then echo ----------------
    reg       hello_req    = 1'b1;    // 1 at power-up -> prints hello once
    reg       hello_active = 1'b0;
    reg [2:0] idx          = 3'd0;
    reg       pend         = 1'b0;    // one received byte waiting to be echoed
    reg [7:0] pend_data    = 8'd0;

    always @(posedge clk) begin
        tx_start <= 1'b0;
        if (rst) begin
            hello_req <= 1'b1; hello_active <= 1'b0; idx <= 0; pend <= 1'b0;
        end else begin
            if (!tx_busy && !tx_start) begin
                if (hello_active) begin
                    tx_data  <= msg_char(idx);
                    tx_start <= 1'b1;
                    if (idx == 3'd6) begin hello_active <= 1'b0; idx <= 0; end
                    else idx <= idx + 1;
                end else if (hello_req) begin
                    hello_active <= 1'b1; hello_req <= 1'b0; idx <= 0;
                end else if (pend) begin
                    tx_data <= pend_data; tx_start <= 1'b1; pend <= 1'b0;
                end
            end
            // new events (written last so they win over the clears above)
            if (btn_press) hello_req <= 1'b1;
            if (rx_valid) begin pend <= 1'b1; pend_data <= rx_data; led <= rx_data; end
        end
    end
endmodule