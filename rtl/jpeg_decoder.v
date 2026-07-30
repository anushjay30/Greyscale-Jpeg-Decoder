`timescale 1ns/1ps

module jpeg_decoder (
    input  wire               clk,
    input  wire               reset,
    input  wire               start,

    input  wire               valid_in,
    input  wire signed [11:0] coeff_in,
    input  wire        [7:0]  quant_in,
    output wire               ready_in,

    output wire        [7:0]  pixel_out,
    output wire        [5:0]  pixel_index,
    output wire               pixel_valid,
    output wire               done,
    output wire               busy
);

    wire loader_start;
    wire loader_busy;
    wire block_ready;

    wire               coefficient_write;
    wire        [5:0]  coefficient_address;
    wire signed [24:0] coefficient_value;

    wire idct_busy;

    // Only accept a new block when the complete decoder is idle.
    assign loader_start = start && !loader_busy && !idct_busy && !block_ready;
    assign busy = loader_busy || idct_busy || block_ready;

    zigzag_reorder zigzag_unit (
        .clk(clk),
        .reset(reset),
        .start(loader_start),
        .valid_in(valid_in),
        .coeff_in(coeff_in),
        .quant_in(quant_in),
        .ready_in(ready_in),
        .coeff_write(coefficient_write),
        .coeff_address(coefficient_address),
        .coeff_out(coefficient_value),
        .block_ready(block_ready),
        .busy(loader_busy)
    );

    idct_2d idct_unit (
        .clk(clk),
        .reset(reset),
        .start(block_ready),
        .coeff_write(coefficient_write),
        .coeff_address(coefficient_address),
        .coeff_in(coefficient_value),
        .pixel_out(pixel_out),
        .pixel_index(pixel_index),
        .pixel_valid(pixel_valid),
        .done(done),
        .busy(idct_busy)
    );

endmodule
