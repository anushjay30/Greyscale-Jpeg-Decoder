`timescale 1ns/1ps

module jpeg_entropy_decoder (
    input  wire               clk,
    input  wire               reset,
    input  wire               start_block,
    input  wire               predictor_reset,

    input  wire               bit_in,
    input  wire               bit_valid,
    output reg                bit_ready,

    input  wire               coeff_ready,
    output reg  signed [11:0] coeff_out,
    output reg         [5:0]  coeff_index,
    output reg                coeff_valid,

    output reg                block_done,
    output reg                error,
    output reg                busy
);

    localparam IDLE          = 4'd0;
    localparam START_DC      = 4'd1;
    localparam WAIT_DC       = 4'd2;
    localparam READ_DC_BITS  = 4'd3;
    localparam OUTPUT_DC     = 4'd4;
    localparam START_AC      = 4'd5;
    localparam WAIT_AC       = 4'd6;
    localparam OUTPUT_ZEROS  = 4'd7;
    localparam READ_AC_BITS  = 4'd8;
    localparam OUTPUT_AC     = 4'd9;
    localparam FILL_EOB      = 4'd10;

    reg [3:0] state;

    wire       huffman_start;
    wire       huffman_table_ac;
    wire       huffman_bit_ready;
    wire [7:0] huffman_symbol;
    wire       huffman_symbol_valid;
    wire       huffman_error;

    reg [3:0]  value_size;
    reg [4:0]  bits_remaining;
    reg [15:0] amplitude_bits;
    reg [4:0]  zeros_remaining;
    reg        zero_run_only;
    reg [5:0]  coefficient_position;

    reg signed [11:0] dc_predictor;
    reg signed [11:0] pending_coefficient;

    assign huffman_start = (state == START_DC) || (state == START_AC);
    assign huffman_table_ac = (state == START_AC);

    standard_huffman_decoder huffman_unit (
        .clk(clk),
        .reset(reset),
        .start(huffman_start),
        .table_ac(huffman_table_ac),
        .bit_in(bit_in),
        .bit_valid(bit_valid),
        .bit_ready(huffman_bit_ready),
        .symbol_out(huffman_symbol),
        .symbol_valid(huffman_symbol_valid),
        .error(huffman_error),
        .busy()
    );

    // JPEG uses an offset-binary representation for negative coefficient bits.
    function signed [11:0] decode_amplitude;
        input [15:0] encoded_bits;
        input [3:0]  size;
        reg   [15:0] threshold;
        reg signed [16:0] decoded_value;
        begin
            if (size == 0) begin
                decode_amplitude = 0;
            end else begin
                threshold = 16'd1 << (size - 1'b1);

                if (encoded_bits < threshold)
                    decoded_value = $signed({1'b0, encoded_bits})
                                  - $signed(17'd1 << size) + 1;
                else
                    decoded_value = $signed({1'b0, encoded_bits});

                decode_amplitude = decoded_value[11:0];
            end
        end
    endfunction

    always @(*) begin
        bit_ready = 0;

        case (state)
            WAIT_DC, WAIT_AC:
                bit_ready = huffman_bit_ready;

            READ_DC_BITS, READ_AC_BITS:
                bit_ready = 1;

            default:
                bit_ready = 0;
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            value_size <= 0;
            bits_remaining <= 0;
            amplitude_bits <= 0;
            zeros_remaining <= 0;
            zero_run_only <= 0;
            coefficient_position <= 0;
            dc_predictor <= 0;
            pending_coefficient <= 0;
            coeff_out <= 0;
            coeff_index <= 0;
            coeff_valid <= 0;
            block_done <= 0;
            error <= 0;
            busy <= 0;
        end else begin
            coeff_valid <= 0;
            block_done <= 0;
            error <= 0;

            if (predictor_reset)
                dc_predictor <= 0;

            case (state)
                IDLE: begin
                    if (start_block) begin
                        coefficient_position <= 0;
                        busy <= 1;
                        state <= START_DC;
                    end
                end

                START_DC:
                    state <= WAIT_DC;

                WAIT_DC: begin
                    if (huffman_error) begin
                        error <= 1;
                        busy <= 0;
                        state <= IDLE;
                    end else if (huffman_symbol_valid) begin
                        if (huffman_symbol > 11) begin
                            error <= 1;
                            busy <= 0;
                            state <= IDLE;
                        end else if (huffman_symbol == 0) begin
                            pending_coefficient <= dc_predictor;
                            state <= OUTPUT_DC;
                        end else begin
                            value_size <= huffman_symbol[3:0];
                            bits_remaining <= huffman_symbol[4:0];
                            amplitude_bits <= 0;
                            state <= READ_DC_BITS;
                        end
                    end
                end

                READ_DC_BITS: begin
                    if (bit_valid) begin
                        amplitude_bits <= {amplitude_bits[14:0], bit_in};

                        if (bits_remaining == 1) begin
                            pending_coefficient <= dc_predictor
                                + decode_amplitude(
                                    {amplitude_bits[14:0], bit_in},
                                    value_size
                                  );
                            dc_predictor <= dc_predictor
                                + decode_amplitude(
                                    {amplitude_bits[14:0], bit_in},
                                    value_size
                                  );
                            bits_remaining <= 0;
                            state <= OUTPUT_DC;
                        end else begin
                            bits_remaining <= bits_remaining - 1'b1;
                        end
                    end
                end

                OUTPUT_DC: begin
                    if (coeff_ready) begin
                        coeff_out <= pending_coefficient;
                        coeff_index <= 0;
                        coeff_valid <= 1;
                        coefficient_position <= 1;
                        state <= START_AC;
                    end
                end

                START_AC:
                    state <= WAIT_AC;

                WAIT_AC: begin
                    if (huffman_error) begin
                        error <= 1;
                        busy <= 0;
                        state <= IDLE;
                    end else if (huffman_symbol_valid) begin
                        if (huffman_symbol == 8'h00) begin
                            state <= FILL_EOB;
                        end else if (huffman_symbol == 8'hf0) begin
                            zeros_remaining <= 16;
                            zero_run_only <= 1;
                            state <= OUTPUT_ZEROS;
                        end else if (huffman_symbol[3:0] == 0) begin
                            error <= 1;
                            busy <= 0;
                            state <= IDLE;
                        end else if ({1'b0, coefficient_position}
                                   + huffman_symbol[7:4] >= 64) begin
                            error <= 1;
                            busy <= 0;
                            state <= IDLE;
                        end else begin
                            value_size <= huffman_symbol[3:0];
                            amplitude_bits <= 0;
                            zero_run_only <= 0;

                            if (huffman_symbol[7:4] == 0) begin
                                bits_remaining <= huffman_symbol[3:0];
                                state <= READ_AC_BITS;
                            end else begin
                                zeros_remaining <= huffman_symbol[7:4];
                                state <= OUTPUT_ZEROS;
                            end
                        end
                    end
                end

                OUTPUT_ZEROS: begin
                    if (coeff_ready) begin
                        coeff_out <= 0;
                        coeff_index <= coefficient_position;
                        coeff_valid <= 1;

                        if (coefficient_position == 63) begin
                            block_done <= 1;
                            busy <= 0;
                            state <= IDLE;
                        end else begin
                            coefficient_position <= coefficient_position + 1'b1;

                            if (zeros_remaining == 1) begin
                                zeros_remaining <= 0;

                                if (zero_run_only)
                                    state <= START_AC;
                                else begin
                                    bits_remaining <= value_size;
                                    state <= READ_AC_BITS;
                                end
                            end else begin
                                zeros_remaining <= zeros_remaining - 1'b1;
                            end
                        end
                    end
                end

                READ_AC_BITS: begin
                    if (bit_valid) begin
                        amplitude_bits <= {amplitude_bits[14:0], bit_in};

                        if (bits_remaining == 1) begin
                            pending_coefficient <= decode_amplitude(
                                {amplitude_bits[14:0], bit_in},
                                value_size
                            );
                            bits_remaining <= 0;
                            state <= OUTPUT_AC;
                        end else begin
                            bits_remaining <= bits_remaining - 1'b1;
                        end
                    end
                end

                OUTPUT_AC: begin
                    if (coeff_ready) begin
                        coeff_out <= pending_coefficient;
                        coeff_index <= coefficient_position;
                        coeff_valid <= 1;

                        if (coefficient_position == 63) begin
                            block_done <= 1;
                            busy <= 0;
                            state <= IDLE;
                        end else begin
                            coefficient_position <= coefficient_position + 1'b1;
                            state <= START_AC;
                        end
                    end
                end

                FILL_EOB: begin
                    if (coeff_ready) begin
                        coeff_out <= 0;
                        coeff_index <= coefficient_position;
                        coeff_valid <= 1;

                        if (coefficient_position == 63) begin
                            block_done <= 1;
                            busy <= 0;
                            state <= IDLE;
                        end else begin
                            coefficient_position <= coefficient_position + 1'b1;
                        end
                    end
                end

                default: begin
                    error <= 1;
                    busy <= 0;
                    state <= IDLE;
                end
            endcase
        end
    end

endmodule
