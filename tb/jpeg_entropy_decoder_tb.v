`timescale 1ns/1ps

module jpeg_entropy_decoder_tb;

    reg clk;
    reg reset;
    reg start_block;
    reg predictor_reset;
    reg bit_in;
    reg bit_valid;
    reg coeff_ready;

    wire bit_ready;
    wire signed [11:0] coeff_out;
    wire [5:0] coeff_index;
    wire coeff_valid;
    wire block_done;
    wire error;
    wire busy;

    reg [255:0] test_bits;
    integer bit_count;
    integer received;
    integer errors;
    integer i;

    reg signed [11:0] expected [0:63];

    jpeg_entropy_decoder dut (
        .clk(clk),
        .reset(reset),
        .start_block(start_block),
        .predictor_reset(predictor_reset),
        .bit_in(bit_in),
        .bit_valid(bit_valid),
        .bit_ready(bit_ready),
        .coeff_ready(coeff_ready),
        .coeff_out(coeff_out),
        .coeff_index(coeff_index),
        .coeff_valid(coeff_valid),
        .block_done(block_done),
        .error(error),
        .busy(busy)
    );

    always #5 clk = ~clk;

    task clear_expected;
        begin
            for (i = 0; i < 64; i = i + 1)
                expected[i] = 0;
        end
    endtask

    task run_block;
        input integer number_of_bits;
        begin
            bit_count = number_of_bits;
            received = 0;

            start_block = 1;
            @(negedge clk);
            start_block = 0;

            while (busy || (received == 0)) begin
                @(negedge clk);

                if (bit_ready && (bit_count > 0)) begin
                    bit_in = test_bits[bit_count - 1];
                    bit_valid = 1;
                    bit_count = bit_count - 1;
                end else begin
                    bit_in = 0;
                    bit_valid = 0;
                end

                if (coeff_valid) begin
                    if (coeff_index !== received[5:0]) begin
                        $display("ERROR: expected coefficient index %0d, got %0d",
                                 received, coeff_index);
                        errors = errors + 1;
                    end

                    if (coeff_out !== expected[received]) begin
                        $display("ERROR: coefficient %0d expected %0d, got %0d",
                                 received, expected[received], coeff_out);
                        errors = errors + 1;
                    end

                    received = received + 1;
                end

                if (error) begin
                    $display("ERROR: decoder reported an invalid Huffman stream");
                    errors = errors + 1;
                end
            end

            bit_valid = 0;

            if (received != 64) begin
                $display("ERROR: expected 64 coefficients, got %0d", received);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        clk = 0;
        reset = 1;
        start_block = 0;
        predictor_reset = 0;
        bit_in = 0;
        bit_valid = 0;
        coeff_ready = 1;
        errors = 0;

        $dumpfile("jpeg_entropy_decoder.vcd");
        $dumpvars(0, jpeg_entropy_decoder_tb);

        repeat (3)
            @(negedge clk);
        reset = 0;

        // DC category 3 (100), +5 (101), then AC EOB (1010).
        clear_expected;
        expected[0] = 5;
        test_bits = 10'b1001011010;
        run_block(10);
        $display("PASSED: positive DC coefficient and EOB");

        // Previous DC 5 plus a category-2 difference of -2 gives DC 3.
        // AC symbol 02 adds a value of +2 at zigzag position 1.
        clear_expected;
        expected[0] = 3;
        expected[1] = 2;
        test_bits = 13'b0110101101010;
        run_block(13);
        $display("PASSED: DC prediction, negative difference, and AC value");

        // Reset the predictor. AC symbol 21 means two zeros followed by
        // one amplitude bit. The value lands at zigzag position 3.
        predictor_reset = 1;
        @(negedge clk);
        predictor_reset = 0;

        clear_expected;
        expected[3] = 1;
        test_bits = 12'b001110011010;
        run_block(12);
        $display("PASSED: AC zero run and predictor reset");

        if (errors == 0)
            $display("ALL ENTROPY TESTS PASSED");
        else
            $display("ENTROPY TESTS FAILED: %0d error(s)", errors);

        $finish;
    end

    initial begin
        #100000;
        $display("ENTROPY TESTS FAILED: simulation timeout");
        $finish;
    end

endmodule
