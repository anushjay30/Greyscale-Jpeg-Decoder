`timescale 1ns/1ps

module zigzag_reorder (
    input  wire               clk,
    input  wire               reset,
    input  wire               start,
    input  wire               valid_in,
    input  wire signed [11:0] coeff_in,
    input  wire        [7:0]  quant_in,

    output wire               ready_in,
    output wire               coeff_write,
    output wire        [5:0]  coeff_address,
    output wire signed [24:0] coeff_out,
    output reg                block_ready,
    output reg                busy
);

    reg [5:0] input_count;

    wire signed [12:0] quant_signed;
    wire signed [24:0] dequantized_value;

    assign ready_in = busy;
    assign coeff_write = busy && valid_in;
    assign coeff_address = zigzag_to_natural(input_count);

    // quant_in is unsigned, so add a zero sign bit before multiplication.
    assign quant_signed = {1'b0, quant_in};
    assign dequantized_value = coeff_in * quant_signed;
    assign coeff_out = dequantized_value;

    // Converts a JPEG zigzag position into a row-major 8x8 address.
    function [5:0] zigzag_to_natural;
        input [5:0] zigzag_index;
        begin
            case (zigzag_index)
                 0: zigzag_to_natural =  0;
                 1: zigzag_to_natural =  1;
                 2: zigzag_to_natural =  8;
                 3: zigzag_to_natural = 16;
                 4: zigzag_to_natural =  9;
                 5: zigzag_to_natural =  2;
                 6: zigzag_to_natural =  3;
                 7: zigzag_to_natural = 10;
                 8: zigzag_to_natural = 17;
                 9: zigzag_to_natural = 24;
                10: zigzag_to_natural = 32;
                11: zigzag_to_natural = 25;
                12: zigzag_to_natural = 18;
                13: zigzag_to_natural = 11;
                14: zigzag_to_natural =  4;
                15: zigzag_to_natural =  5;
                16: zigzag_to_natural = 12;
                17: zigzag_to_natural = 19;
                18: zigzag_to_natural = 26;
                19: zigzag_to_natural = 33;
                20: zigzag_to_natural = 40;
                21: zigzag_to_natural = 48;
                22: zigzag_to_natural = 41;
                23: zigzag_to_natural = 34;
                24: zigzag_to_natural = 27;
                25: zigzag_to_natural = 20;
                26: zigzag_to_natural = 13;
                27: zigzag_to_natural =  6;
                28: zigzag_to_natural =  7;
                29: zigzag_to_natural = 14;
                30: zigzag_to_natural = 21;
                31: zigzag_to_natural = 28;
                32: zigzag_to_natural = 35;
                33: zigzag_to_natural = 42;
                34: zigzag_to_natural = 49;
                35: zigzag_to_natural = 56;
                36: zigzag_to_natural = 57;
                37: zigzag_to_natural = 50;
                38: zigzag_to_natural = 43;
                39: zigzag_to_natural = 36;
                40: zigzag_to_natural = 29;
                41: zigzag_to_natural = 22;
                42: zigzag_to_natural = 15;
                43: zigzag_to_natural = 23;
                44: zigzag_to_natural = 30;
                45: zigzag_to_natural = 37;
                46: zigzag_to_natural = 44;
                47: zigzag_to_natural = 51;
                48: zigzag_to_natural = 58;
                49: zigzag_to_natural = 59;
                50: zigzag_to_natural = 52;
                51: zigzag_to_natural = 45;
                52: zigzag_to_natural = 38;
                53: zigzag_to_natural = 31;
                54: zigzag_to_natural = 39;
                55: zigzag_to_natural = 46;
                56: zigzag_to_natural = 53;
                57: zigzag_to_natural = 60;
                58: zigzag_to_natural = 61;
                59: zigzag_to_natural = 54;
                60: zigzag_to_natural = 47;
                61: zigzag_to_natural = 55;
                62: zigzag_to_natural = 62;
                63: zigzag_to_natural = 63;
                default: zigzag_to_natural = 0;
            endcase
        end
    endfunction

    always @(posedge clk) begin
        if (reset) begin
            input_count <= 0;
            block_ready <= 0;
            busy <= 0;
        end else begin
            block_ready <= 0;

            if (start && !busy) begin
                input_count <= 0;
                busy <= 1;
            end else if (coeff_write) begin
                if (input_count == 63) begin
                    input_count <= 0;
                    block_ready <= 1;
                    busy <= 0;
                end else begin
                    input_count <= input_count + 1'b1;
                end
            end
        end
    end

endmodule
