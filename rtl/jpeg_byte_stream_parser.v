`timescale 1ns/1ps

// Parses a baseline JPEG byte stream: reads SOI/DQT/SOF0/DHT/SOS/EOI markers,
// extracts image width, height, and one quantization table, removes 0xFF00
// stuffing from the entropy-coded data, and serializes that data one bit at
// a time for jpeg_pipeline. Only single-component (grayscale) baseline
// frames are supported; DHT segments are skipped because the downstream
// Huffman decoder only implements the standard tables.
module jpeg_byte_stream_parser (
    input  wire        clk,
    input  wire        reset,

    input  wire [7:0]  byte_in,
    input  wire        byte_valid,
    output wire        byte_ready,

    output reg  [15:0] image_width,
    output reg  [15:0] image_height,
    output reg         header_valid,

    output reg          quant_write,
    output reg  [5:0]   quant_address,
    output reg  [7:0]   quant_value,

    output wire         bit_out,
    output wire         bit_valid_out,
    input  wire         bit_ready_in,

    output reg          scan_start,
    output reg          restart_marker,
    output reg          frame_done,
    output reg          error
);

    localparam ST_WAIT_SOI_FF   = 5'd0;
    localparam ST_WAIT_SOI_D8   = 5'd1;
    localparam ST_FIND_FF       = 5'd2;
    localparam ST_READ_MARKER   = 5'd3;
    localparam ST_LEN_HI        = 5'd4;
    localparam ST_LEN_LO        = 5'd5;
    localparam ST_DQT_ID        = 5'd6;
    localparam ST_DQT_VAL       = 5'd7;
    localparam ST_SOF_PRECISION = 5'd8;
    localparam ST_SOF_HEIGHT_HI = 5'd9;
    localparam ST_SOF_HEIGHT_LO = 5'd10;
    localparam ST_SOF_WIDTH_HI  = 5'd11;
    localparam ST_SOF_WIDTH_LO  = 5'd12;
    localparam ST_SOF_NCOMP     = 5'd13;
    localparam ST_SOF_DONE      = 5'd14;
    localparam ST_SKIP          = 5'd15;
    localparam ST_SOS_NCOMP     = 5'd16;
    localparam ST_SOS_DONE      = 5'd17;
    localparam ST_ENTROPY_FETCH = 5'd18;
    localparam ST_ENTROPY_STUFF = 5'd19;
    localparam ST_ENTROPY_SEND  = 5'd20;
    localparam ST_DONE          = 5'd21;

    reg [4:0] state;
    reg [4:0] skip_return_state;

    reg [7:0]  marker_code;
    reg [7:0]  len_hi;
    reg [15:0] bytes_remaining;
    reg [5:0]  dqt_count;

    reg [7:0] entropy_byte;
    reg [2:0] bit_index;

    // 2-byte marker segment length includes the length field itself.
    wire [15:0] segment_length = {len_hi, byte_in};
    wire [15:0] segment_data_length = segment_length - 16'd2;

    // No new byte is needed while a fetched byte is still being shifted out
    // as bits, or while a completed pass-through state is settling.
    assign byte_ready = (state != ST_ENTROPY_SEND) && (state != ST_DONE)
                      && (state != ST_SOF_DONE) && (state != ST_SOS_DONE);

    assign bit_valid_out = (state == ST_ENTROPY_SEND);
    assign bit_out = entropy_byte[bit_index];

    always @(posedge clk) begin
        if (reset) begin
            state <= ST_WAIT_SOI_FF;
            skip_return_state <= ST_FIND_FF;
            marker_code <= 0;
            len_hi <= 0;
            bytes_remaining <= 0;
            dqt_count <= 0;
            entropy_byte <= 0;
            bit_index <= 0;
            image_width <= 0;
            image_height <= 0;
            header_valid <= 0;
            quant_write <= 0;
            quant_address <= 0;
            quant_value <= 0;
            scan_start <= 0;
            restart_marker <= 0;
            frame_done <= 0;
            error <= 0;
        end else begin
            header_valid <= 0;
            quant_write <= 0;
            scan_start <= 0;
            restart_marker <= 0;
            frame_done <= 0;
            error <= 0;

            case (state)
                // A real JPEG file must begin with the SOI marker.
                ST_WAIT_SOI_FF: if (byte_valid) begin
                    if (byte_in == 8'hFF)
                        state <= ST_WAIT_SOI_D8;
                end

                ST_WAIT_SOI_D8: if (byte_valid) begin
                    if (byte_in == 8'hD8)
                        state <= ST_FIND_FF;
                    else
                        state <= ST_WAIT_SOI_FF;
                end

                ST_FIND_FF: if (byte_valid) begin
                    if (byte_in == 8'hFF)
                        state <= ST_READ_MARKER;
                end

                ST_READ_MARKER: if (byte_valid) begin
                    if (byte_in == 8'hFF) begin
                        // Fill byte before the real marker code; stay here.
                    end else begin
                        marker_code <= byte_in;

                        case (byte_in)
                            8'hD9: begin
                                frame_done <= 1;
                                state <= ST_DONE;
                            end
                            8'hD0, 8'hD1, 8'hD2, 8'hD3,
                            8'hD4, 8'hD5, 8'hD6, 8'hD7, 8'hD8:
                                state <= ST_FIND_FF;
                            default:
                                state <= ST_LEN_HI;
                        endcase
                    end
                end

                ST_LEN_HI: if (byte_valid) begin
                    len_hi <= byte_in;
                    state <= ST_LEN_LO;
                end

                ST_LEN_LO: if (byte_valid) begin
                    bytes_remaining <= segment_data_length;

                    case (marker_code)
                        8'hDB: state <= ST_DQT_ID;
                        8'hC0: state <= ST_SOF_PRECISION;
                        8'hDA: state <= ST_SOS_NCOMP;
                        default: begin
                            if (segment_data_length == 16'd0) begin
                                state <= ST_FIND_FF;
                            end else begin
                                skip_return_state <= ST_FIND_FF;
                                state <= ST_SKIP;
                            end
                        end
                    endcase
                end

                // Quantization table: one ID byte, then 64 values in zigzag
                // order. A DQT segment may hold more than one table.
                ST_DQT_ID: if (byte_valid) begin
                    bytes_remaining <= bytes_remaining - 1'b1;
                    dqt_count <= 0;
                    state <= ST_DQT_VAL;
                end

                ST_DQT_VAL: if (byte_valid) begin
                    quant_write <= 1;
                    quant_address <= dqt_count;
                    quant_value <= byte_in;
                    bytes_remaining <= bytes_remaining - 1'b1;

                    if (dqt_count == 6'd63) begin
                        if (bytes_remaining == 16'd1)
                            state <= ST_FIND_FF;
                        else
                            state <= ST_DQT_ID;
                    end else begin
                        dqt_count <= dqt_count + 1'b1;
                    end
                end

                ST_SOF_PRECISION: if (byte_valid) begin
                    bytes_remaining <= bytes_remaining - 1'b1;
                    state <= ST_SOF_HEIGHT_HI;
                end

                ST_SOF_HEIGHT_HI: if (byte_valid) begin
                    image_height[15:8] <= byte_in;
                    bytes_remaining <= bytes_remaining - 1'b1;
                    state <= ST_SOF_HEIGHT_LO;
                end

                ST_SOF_HEIGHT_LO: if (byte_valid) begin
                    image_height[7:0] <= byte_in;
                    bytes_remaining <= bytes_remaining - 1'b1;
                    state <= ST_SOF_WIDTH_HI;
                end

                ST_SOF_WIDTH_HI: if (byte_valid) begin
                    image_width[15:8] <= byte_in;
                    bytes_remaining <= bytes_remaining - 1'b1;
                    state <= ST_SOF_WIDTH_LO;
                end

                ST_SOF_WIDTH_LO: if (byte_valid) begin
                    image_width[7:0] <= byte_in;
                    bytes_remaining <= bytes_remaining - 1'b1;
                    state <= ST_SOF_NCOMP;
                end

                ST_SOF_NCOMP: if (byte_valid) begin
                    bytes_remaining <= bytes_remaining - 1'b1;

                    if (byte_in != 8'd1) begin
                        // Only single-component grayscale frames are supported.
                        error <= 1;
                        state <= ST_DONE;
                    end else begin
                        // Skip the one component's 3 descriptor bytes.
                        skip_return_state <= ST_SOF_DONE;
                        state <= ST_SKIP;
                    end
                end

                ST_SOF_DONE: begin
                    header_valid <= 1;
                    state <= ST_FIND_FF;
                end

                ST_SKIP: if (byte_valid) begin
                    if (bytes_remaining == 16'd1)
                        state <= skip_return_state;
                    else
                        bytes_remaining <= bytes_remaining - 1'b1;
                end

                ST_SOS_NCOMP: if (byte_valid) begin
                    bytes_remaining <= bytes_remaining - 1'b1;

                    if (byte_in != 8'd1) begin
                        error <= 1;
                        state <= ST_DONE;
                    end else begin
                        // Skip component selector/table bytes and the
                        // spectral-selection/approximation bytes; only the
                        // standard tables and full-spectrum baseline scans
                        // are supported.
                        skip_return_state <= ST_SOS_DONE;
                        state <= ST_SKIP;
                    end
                end

                ST_SOS_DONE: begin
                    scan_start <= 1;
                    state <= ST_ENTROPY_FETCH;
                end

                ST_ENTROPY_FETCH: if (byte_valid) begin
                    if (byte_in == 8'hFF) begin
                        state <= ST_ENTROPY_STUFF;
                    end else begin
                        entropy_byte <= byte_in;
                        bit_index <= 3'd7;
                        state <= ST_ENTROPY_SEND;
                    end
                end

                ST_ENTROPY_STUFF: if (byte_valid) begin
                    if (byte_in == 8'h00) begin
                        // 0xFF00 stuffing: the real data byte is 0xFF.
                        entropy_byte <= 8'hFF;
                        bit_index <= 3'd7;
                        state <= ST_ENTROPY_SEND;
                    end else if ((byte_in >= 8'hD0) && (byte_in <= 8'hD7)) begin
                        restart_marker <= 1;
                        state <= ST_ENTROPY_FETCH;
                    end else if (byte_in == 8'hD9) begin
                        frame_done <= 1;
                        state <= ST_DONE;
                    end else begin
                        error <= 1;
                        state <= ST_DONE;
                    end
                end

                ST_ENTROPY_SEND: if (bit_ready_in) begin
                    if (bit_index == 3'd0)
                        state <= ST_ENTROPY_FETCH;
                    else
                        bit_index <= bit_index - 1'b1;
                end

                ST_DONE: begin
                    // Parsing finished; remain here until reset.
                end

                default: state <= ST_DONE;
            endcase
        end
    end

endmodule
