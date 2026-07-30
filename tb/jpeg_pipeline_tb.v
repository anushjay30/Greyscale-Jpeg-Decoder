`timescale 1ns/1ps

module jpeg_pipeline_tb;

    reg clk;
    reg reset;
    reg start;
    reg predictor_reset;
    reg bit_in;
    reg bit_valid;
    reg quant_write;
    reg [5:0] quant_address;
    reg [7:0] quant_value;

    wire bit_ready;
    wire [7:0] pixel_out;
    wire [5:0] pixel_index;
    wire pixel_valid;
    wire done;
    wire error;
    wire busy;

    reg [15:0] encoded_block;
    integer bits_left;
    integer pixels_received;
    integer errors;
    integer i;

    jpeg_pipeline dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .predictor_reset(predictor_reset),
        .bit_in(bit_in),
        .bit_valid(bit_valid),
        .bit_ready(bit_ready),
        .quant_write(quant_write),
        .quant_address(quant_address),
        .quant_value(quant_value),
        .pixel_out(pixel_out),
        .pixel_index(pixel_index),
        .pixel_valid(pixel_valid),
        .done(done),
        .error(error),
        .busy(busy)
    );

    always #5 clk = ~clk;

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        predictor_reset = 0;
        bit_in = 0;
        bit_valid = 0;
        quant_write = 0;
        quant_address = 0;
        quant_value = 0;
        pixels_received = 0;
        errors = 0;

        $dumpfile("jpeg_pipeline.vcd");
        $dumpvars(0, jpeg_pipeline_tb);

        repeat (3)
            @(negedge clk);
        reset = 0;

        // Load a simple all-ones quantization table in zigzag order.
        for (i = 0; i < 64; i = i + 1) begin
            quant_write = 1;
            quant_address = i[5:0];
            quant_value = 1;
            @(negedge clk);
        end
        quant_write = 0;

        predictor_reset = 1;
        @(negedge clk);
        predictor_reset = 0;

        // DC category 3, value +5, then EOB.
        encoded_block = 16'b0000001001011010;
        bits_left = 10;

        start = 1;
        @(negedge clk);
        start = 0;

        while (!done) begin
            @(negedge clk);

            if (bit_ready && (bits_left > 0)) begin
                bit_in = encoded_block[bits_left - 1];
                bit_valid = 1;
                bits_left = bits_left - 1;
            end else begin
                bit_in = 0;
                bit_valid = 0;
            end

            if (pixel_valid) begin
                if (pixel_index !== pixels_received[5:0]) begin
                    $display("ERROR: expected pixel index %0d, got %0d",
                             pixels_received, pixel_index);
                    errors = errors + 1;
                end

                if (pixel_out !== 8'd129) begin
                    $display("ERROR: pixel %0d expected 129, got %0d",
                             pixels_received, pixel_out);
                    errors = errors + 1;
                end

                pixels_received = pixels_received + 1;
            end

            if (error) begin
                $display("ERROR: pipeline reported an invalid bitstream");
                errors = errors + 1;
            end
        end

        bit_valid = 0;

        if (pixels_received != 64) begin
            $display("ERROR: expected 64 pixels, got %0d", pixels_received);
            errors = errors + 1;
        end

        if (errors == 0)
            $display("ALL PIPELINE TESTS PASSED");
        else
            $display("PIPELINE TESTS FAILED: %0d error(s)", errors);

        $finish;
    end

    initial begin
        #100000;
        $display("PIPELINE TESTS FAILED: simulation timeout");
        $finish;
    end

endmodule
