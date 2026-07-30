`timescale 1ns/1ps

// Top-level grayscale JPEG file decoder. Connects the byte-stream/marker
// parser to the existing entropy+IDCT pipeline and sequences one 8x8 block
// at a time across the whole image, producing an absolute (x, y) pixel
// stream. Image width and height must each be a multiple of 8.
module jpeg_file_decoder (
    input  wire        clk,
    input  wire        reset,

    input  wire [7:0]  byte_in,
    input  wire        byte_valid,
    output wire        byte_ready,

    output wire [15:0] image_width,
    output wire [15:0] image_height,

    output wire [7:0]  pixel_out,
    output wire [15:0] pixel_x,
    output wire [15:0] pixel_y,
    output wire        pixel_valid,

    output reg          frame_done,
    output reg          error,
    output wire          busy
);

    localparam FD_WAIT_HEADER = 3'd0;
    localparam FD_WAIT_IDLE   = 3'd1;
    localparam FD_START_BLOCK = 3'd2;
    localparam FD_RUN_BLOCK   = 3'd3;
    localparam FD_NEXT_BLOCK  = 3'd4;
    localparam FD_DONE        = 3'd5;

    reg [2:0]  state;
    reg [15:0] block_col;
    reg [15:0] block_row;
    reg        pending_restart;

    reg pipeline_start;
    reg pipeline_predictor_reset;

    wire        parser_error;
    wire        scan_start;
    wire        restart_marker_pulse;
    wire        header_valid;

    wire               quant_write;
    wire        [5:0]  quant_address;
    wire        [7:0]  quant_value;
    wire               bit_out;
    wire               bit_valid_out;
    wire               pipeline_bit_ready;

    wire [7:0] pipeline_pixel_out;
    wire [5:0] pipeline_pixel_index;
    wire       pipeline_pixel_valid;
    wire       pipeline_done;
    wire       pipeline_error;
    wire       pipeline_busy;

    // Number of whole 8x8 blocks across and down the image.
    wire [15:0] blocks_x = {3'b000, image_width[15:3]};
    wire [15:0] blocks_y = {3'b000, image_height[15:3]};

    jpeg_byte_stream_parser parser (
        .clk(clk),
        .reset(reset),
        .byte_in(byte_in),
        .byte_valid(byte_valid),
        .byte_ready(byte_ready),
        .image_width(image_width),
        .image_height(image_height),
        .header_valid(header_valid),
        .quant_write(quant_write),
        .quant_address(quant_address),
        .quant_value(quant_value),
        .bit_out(bit_out),
        .bit_valid_out(bit_valid_out),
        .bit_ready_in(pipeline_bit_ready),
        .scan_start(scan_start),
        .restart_marker(restart_marker_pulse),
        .frame_done(),
        .error(parser_error)
    );

    jpeg_pipeline pipeline (
        .clk(clk),
        .reset(reset),
        .start(pipeline_start),
        .predictor_reset(pipeline_predictor_reset),
        .bit_in(bit_out),
        .bit_valid(bit_valid_out),
        .bit_ready(pipeline_bit_ready),
        .quant_write(quant_write),
        .quant_address(quant_address),
        .quant_value(quant_value),
        .pixel_out(pipeline_pixel_out),
        .pixel_index(pipeline_pixel_index),
        .pixel_valid(pipeline_pixel_valid),
        .done(pipeline_done),
        .error(pipeline_error),
        .busy(pipeline_busy)
    );

    assign pixel_out = pipeline_pixel_out;
    assign pixel_valid = pipeline_pixel_valid;
    assign pixel_x = (block_col << 3) + {13'b0, pipeline_pixel_index[2:0]};
    assign pixel_y = (block_row << 3) + {13'b0, pipeline_pixel_index[5:3]};
    assign busy = (state != FD_DONE);

    always @(posedge clk) begin
        if (reset) begin
            state <= FD_WAIT_HEADER;
            block_col <= 0;
            block_row <= 0;
            pending_restart <= 0;
            pipeline_start <= 0;
            pipeline_predictor_reset <= 0;
            frame_done <= 0;
            error <= 0;
        end else begin
            pipeline_start <= 0;
            pipeline_predictor_reset <= 0;
            frame_done <= 0;

            if (parser_error || pipeline_error)
                error <= 1;

            if (restart_marker_pulse)
                pending_restart <= 1;

            case (state)
                FD_WAIT_HEADER: begin
                    if (scan_start) begin
                        block_col <= 0;
                        block_row <= 0;
                        pending_restart <= 0;
                        state <= FD_WAIT_IDLE;
                    end
                end

                // Make sure the block core has settled before starting.
                FD_WAIT_IDLE: begin
                    if (!pipeline_busy)
                        state <= FD_START_BLOCK;
                end

                FD_START_BLOCK: begin
                    pipeline_start <= 1;
                    pipeline_predictor_reset <= pending_restart
                        || ((block_col == 16'd0) && (block_row == 16'd0));
                    pending_restart <= 0;
                    state <= FD_RUN_BLOCK;
                end

                FD_RUN_BLOCK: begin
                    if (pipeline_done)
                        state <= FD_NEXT_BLOCK;
                end

                FD_NEXT_BLOCK: begin
                    if (block_col == blocks_x - 16'd1) begin
                        block_col <= 0;

                        if (block_row == blocks_y - 16'd1) begin
                            frame_done <= 1;
                            state <= FD_DONE;
                        end else begin
                            block_row <= block_row + 1'b1;
                            state <= FD_WAIT_IDLE;
                        end
                    end else begin
                        block_col <= block_col + 1'b1;
                        state <= FD_WAIT_IDLE;
                    end
                end

                FD_DONE: begin
                    // Whole image decoded; remain here until reset.
                end

                default: state <= FD_DONE;
            endcase
        end
    end

endmodule
