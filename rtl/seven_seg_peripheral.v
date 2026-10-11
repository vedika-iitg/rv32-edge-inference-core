`timescale 1ns/1ps

module seven_seg_peripheral (
    input         clk,
    input         reset_n,
    input         sel_7seg,
    input         wr_en,
    input  [31:0] wr_data,
    output reg [6:0] seg_out,
    output reg [3:0] anode_out
);

    reg [31:0] display_data;
    reg [19:0] refresh_counter;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            display_data <= 32'h0;
        else if (sel_7seg && wr_en)
            display_data <= wr_data;
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            refresh_counter <= 20'd0;
        else
            refresh_counter <= refresh_counter + 20'd1;
    end

    wire [1:0] active_digit = refresh_counter[19:18];
    reg  [3:0] current_nibble;

    always @(*) begin
        case (active_digit)
            2'b00: begin anode_out = 4'b1110; current_nibble = display_data[3:0];   end
            2'b01: begin anode_out = 4'b1101; current_nibble = display_data[7:4];   end
            2'b10: begin anode_out = 4'b1011; current_nibble = display_data[11:8];  end
            2'b11: begin anode_out = 4'b0111; current_nibble = display_data[15:12]; end
        endcase
    end

    always @(*) begin
        case (current_nibble)
            4'h0: seg_out = 7'b1000000;
            4'h1: seg_out = 7'b1111001;
            4'h2: seg_out = 7'b0100100;
            4'h3: seg_out = 7'b0110000;
            4'h4: seg_out = 7'b0011001;
            4'h5: seg_out = 7'b0010010;
            4'h6: seg_out = 7'b0000010;
            4'h7: seg_out = 7'b1111000;
            4'h8: seg_out = 7'b0000000;
            4'h9: seg_out = 7'b0010000;
            4'hA: seg_out = 7'b0001000;
            4'hB: seg_out = 7'b0000011;
            4'hC: seg_out = 7'b1000110;
            4'hD: seg_out = 7'b0100001;
            4'hE: seg_out = 7'b0000110;
            default: seg_out = 7'b0001110;
        endcase
    end
endmodule