`timescale 1ns/1ps

module jpeg_pipeline (
    input  wire       clk,
    input  wire       reset,
    input  wire       start,
    input  wire       predictor_reset,

    input  wire       bit_in,
    input  wire       bit_valid,
    output wire       bit_ready,

    input  wire       quant_write,
    input  wire [5:0] quant_address,
    input  wire [7:0] quant_value,

    output wire [7:0] pixel_out,
    output wire [5:0] pixel_index,
    output wire       pixel_valid,
    output wire       done,
    output wire       error,
    output wire       busy
);

    reg [7:0] quantization_table [0:63];

    wire signed [11:0] entropy_coefficient;
    wire        [5:0]  entropy_index;
    wire               entropy_valid;
    wire               entropy_busy;

    wire coefficient_ready;
    wire core_busy;

    always @(posedge clk) begin
        if (quant_write)
            quantization_table[quant_address] <= quant_value;
    end

    jpeg_entropy_decoder entropy_unit (
        .clk(clk),
        .reset(reset),
        .start_block(start && !busy),
        .predictor_reset(predictor_reset),
        .bit_in(bit_in),
        .bit_valid(bit_valid),
        .bit_ready(bit_ready),
        .coeff_ready(coefficient_ready),
        .coeff_out(entropy_coefficient),
        .coeff_index(entropy_index),
        .coeff_valid(entropy_valid),
        .block_done(),
        .error(error),
        .busy(entropy_busy)
    );

    jpeg_decoder block_unit (
        .clk(clk),
        .reset(reset),
        .start(start && !busy),
        .valid_in(entropy_valid),
        .coeff_in(entropy_coefficient),
        .quant_in(quantization_table[entropy_index]),
        .ready_in(coefficient_ready),
        .pixel_out(pixel_out),
        .pixel_index(pixel_index),
        .pixel_valid(pixel_valid),
        .done(done),
        .busy(core_busy)
    );

    assign busy = entropy_busy || core_busy;

endmodule
