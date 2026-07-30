`timescale 1ns/1ps

module idct_2d (
    input  wire               clk,
    input  wire               reset,
    input  wire               start,

    input  wire               coeff_write,
    input  wire        [5:0]  coeff_address,
    input  wire signed [24:0] coeff_in,

    output reg         [7:0]  pixel_out,
    output reg         [5:0]  pixel_index,
    output reg                pixel_valid,
    output reg                done,
    output reg                busy
);

    localparam IDLE        = 2'd0;
    localparam ROW_IDCT    = 2'd1;
    localparam COLUMN_IDCT = 2'd2;

    reg [1:0] state;
    reg [5:0] count;

    // The input block is stored in normal row-major order.
    reg signed [24:0] coefficient_memory [0:63];

    // The first 1D IDCT pass is stored here before the column pass.
    reg signed [47:0] temporary_memory [0:63];

    wire [2:0] row_number;
    wire [2:0] column_number;

    integer k;
    reg signed [47:0] row_sum;
    reg signed [63:0] column_sum;

    assign row_number = count[5:3];
    assign column_number = count[2:0];

    // IDCT constants are C(u) * cos((2x + 1)u*pi/16), scaled by 256.
    function signed [9:0] idct_constant;
        input [2:0] position;
        input [2:0] frequency;
        begin
            case ({position, frequency})
                6'b000000: idct_constant =  10'sd181;
                6'b000001: idct_constant =  10'sd251;
                6'b000010: idct_constant =  10'sd237;
                6'b000011: idct_constant =  10'sd213;
                6'b000100: idct_constant =  10'sd181;
                6'b000101: idct_constant =  10'sd142;
                6'b000110: idct_constant =   10'sd98;
                6'b000111: idct_constant =   10'sd50;

                6'b001000: idct_constant =  10'sd181;
                6'b001001: idct_constant =  10'sd213;
                6'b001010: idct_constant =   10'sd98;
                6'b001011: idct_constant =  -10'sd50;
                6'b001100: idct_constant = -10'sd181;
                6'b001101: idct_constant = -10'sd251;
                6'b001110: idct_constant = -10'sd237;
                6'b001111: idct_constant = -10'sd142;

                6'b010000: idct_constant =  10'sd181;
                6'b010001: idct_constant =  10'sd142;
                6'b010010: idct_constant =  -10'sd98;
                6'b010011: idct_constant = -10'sd251;
                6'b010100: idct_constant = -10'sd181;
                6'b010101: idct_constant =   10'sd50;
                6'b010110: idct_constant =  10'sd237;
                6'b010111: idct_constant =  10'sd213;

                6'b011000: idct_constant =  10'sd181;
                6'b011001: idct_constant =   10'sd50;
                6'b011010: idct_constant = -10'sd237;
                6'b011011: idct_constant = -10'sd142;
                6'b011100: idct_constant =  10'sd181;
                6'b011101: idct_constant =  10'sd213;
                6'b011110: idct_constant =  -10'sd98;
                6'b011111: idct_constant = -10'sd251;

                6'b100000: idct_constant =  10'sd181;
                6'b100001: idct_constant =  -10'sd50;
                6'b100010: idct_constant = -10'sd237;
                6'b100011: idct_constant =  10'sd142;
                6'b100100: idct_constant =  10'sd181;
                6'b100101: idct_constant = -10'sd213;
                6'b100110: idct_constant =  -10'sd98;
                6'b100111: idct_constant =  10'sd251;

                6'b101000: idct_constant =  10'sd181;
                6'b101001: idct_constant = -10'sd142;
                6'b101010: idct_constant =  -10'sd98;
                6'b101011: idct_constant =  10'sd251;
                6'b101100: idct_constant = -10'sd181;
                6'b101101: idct_constant =  -10'sd50;
                6'b101110: idct_constant =  10'sd237;
                6'b101111: idct_constant = -10'sd213;

                6'b110000: idct_constant =  10'sd181;
                6'b110001: idct_constant = -10'sd213;
                6'b110010: idct_constant =   10'sd98;
                6'b110011: idct_constant =   10'sd50;
                6'b110100: idct_constant = -10'sd181;
                6'b110101: idct_constant =  10'sd251;
                6'b110110: idct_constant = -10'sd237;
                6'b110111: idct_constant =  10'sd142;

                6'b111000: idct_constant =  10'sd181;
                6'b111001: idct_constant = -10'sd251;
                6'b111010: idct_constant =  10'sd237;
                6'b111011: idct_constant = -10'sd213;
                6'b111100: idct_constant =  10'sd181;
                6'b111101: idct_constant = -10'sd142;
                6'b111110: idct_constant =   10'sd98;
                6'b111111: idct_constant =  -10'sd50;
                default:   idct_constant = 0;
            endcase
        end
    endfunction

    // Adds the JPEG level shift and limits the result to an 8-bit pixel.
    function [7:0] make_pixel;
        input signed [63:0] value;
        reg signed [63:0] rounded_value;
        begin
            if (value >= 0)
                rounded_value = (value + 64'sd131072) >>> 18;
            else
                rounded_value = -(((-value) + 64'sd131072) >>> 18);

            rounded_value = rounded_value + 64'sd128;

            if (rounded_value < 0)
                make_pixel = 8'd0;
            else if (rounded_value > 255)
                make_pixel = 8'd255;
            else
                make_pixel = rounded_value[7:0];
        end
    endfunction

    // First pass: perform a 1D IDCT across one row.
    always @(*) begin
        row_sum = 0;
        for (k = 0; k < 8; k = k + 1) begin
            row_sum = row_sum
                    + $signed(coefficient_memory[(row_number * 8) + k])
                    * $signed(idct_constant(column_number, k));
        end
    end

    // Second pass: perform a 1D IDCT down one column.
    always @(*) begin
        column_sum = 0;
        for (k = 0; k < 8; k = k + 1) begin
            column_sum = column_sum
                       + $signed(temporary_memory[(k * 8) + column_number])
                       * $signed(idct_constant(row_number, k));
        end
    end

    always @(posedge clk) begin
        if (coeff_write)
            coefficient_memory[coeff_address] <= coeff_in;

        if (reset) begin
            state <= IDLE;
            count <= 0;
            pixel_out <= 0;
            pixel_index <= 0;
            pixel_valid <= 0;
            done <= 0;
            busy <= 0;
        end else begin
            pixel_valid <= 0;
            done <= 0;

            case (state)
                IDLE: begin
                    if (start) begin
                        count <= 0;
                        busy <= 1;
                        state <= ROW_IDCT;
                    end
                end

                ROW_IDCT: begin
                    temporary_memory[count] <= row_sum;

                    if (count == 63) begin
                        count <= 0;
                        state <= COLUMN_IDCT;
                    end else begin
                        count <= count + 1'b1;
                    end
                end

                COLUMN_IDCT: begin
                    pixel_out <= make_pixel(column_sum);
                    pixel_index <= count;
                    pixel_valid <= 1;

                    if (count == 63) begin
                        count <= 0;
                        done <= 1;
                        busy <= 0;
                        state <= IDLE;
                    end else begin
                        count <= count + 1'b1;
                    end
                end

                default: begin
                    state <= IDLE;
                    busy <= 0;
                end
            endcase
        end
    end

endmodule
