`timescale 1ns/1ps

module jpeg_decoder_tb;

    reg clk;
    reg reset;
    reg start;
    reg valid_in;
    reg signed [11:0] coeff_in;
    reg [7:0] quant_in;

    wire ready_in;
    wire [7:0] pixel_out;
    wire [5:0] pixel_index;
    wire pixel_valid;
    wire done;
    wire busy;

    integer errors;
    integer received;
    integer test_errors;
    integer i;

    jpeg_decoder dut (
        .clk(clk),
        .reset(reset),
        .start(start),
        .valid_in(valid_in),
        .coeff_in(coeff_in),
        .quant_in(quant_in),
        .ready_in(ready_in),
        .pixel_out(pixel_out),
        .pixel_index(pixel_index),
        .pixel_valid(pixel_valid),
        .done(done),
        .busy(busy)
    );

    always #5 clk = ~clk;

    function integer expected_ac_pixel;
        input integer x_position;
        begin
            case (x_position)
                0: expected_ac_pixel = 145;
                1: expected_ac_pixel = 143;
                2: expected_ac_pixel = 138;
                3: expected_ac_pixel = 131;
                4: expected_ac_pixel = 125;
                5: expected_ac_pixel = 118;
                6: expected_ac_pixel = 113;
                7: expected_ac_pixel = 111;
                default: expected_ac_pixel = 0;
            endcase
        end
    endfunction

    task begin_block;
        begin
            while (busy)
                @(negedge clk);

            start = 1;
            @(negedge clk);
            start = 0;
        end
    endtask

    task send_dc_block;
        input integer dc_coefficient;
        input integer dc_quantizer;
        input integer expected_pixel;
        begin
            begin_block;

            for (i = 0; i < 64; i = i + 1) begin
                while (!ready_in)
                    @(negedge clk);

                valid_in = 1;
                coeff_in = (i == 0) ? dc_coefficient : 0;
                quant_in = (i == 0) ? dc_quantizer : 1;
                @(negedge clk);
            end

            valid_in = 0;
            coeff_in = 0;
            quant_in = 0;

            received = 0;
            test_errors = 0;

            while (received < 64) begin
                @(negedge clk);
                if (pixel_valid) begin
                    if (pixel_index !== received[5:0]) begin
                        $display("ERROR: expected pixel index %0d, got %0d",
                                 received, pixel_index);
                        errors = errors + 1;
                        test_errors = test_errors + 1;
                    end

                    if (pixel_out !== expected_pixel[7:0]) begin
                        $display("ERROR: pixel %0d expected %0d, got %0d",
                                 received, expected_pixel, pixel_out);
                        errors = errors + 1;
                        test_errors = test_errors + 1;
                    end

                    received = received + 1;
                end
            end

            if (test_errors == 0)
                $display("PASSED: DC block produced 64 pixels with value %0d",
                         expected_pixel);
        end
    endtask

    task send_ac_block;
        integer expected_pixel;
        begin
            begin_block;

            // Zigzag input 1 maps to the first horizontal AC coefficient.
            for (i = 0; i < 64; i = i + 1) begin
                while (!ready_in)
                    @(negedge clk);

                valid_in = 1;
                coeff_in = (i == 1) ? 100 : 0;
                quant_in = 1;
                @(negedge clk);
            end

            valid_in = 0;
            coeff_in = 0;
            quant_in = 0;

            received = 0;
            test_errors = 0;

            while (received < 64) begin
                @(negedge clk);
                if (pixel_valid) begin
                    expected_pixel = expected_ac_pixel(received % 8);

                    if (pixel_index !== received[5:0]) begin
                        $display("ERROR: expected pixel index %0d, got %0d",
                                 received, pixel_index);
                        errors = errors + 1;
                        test_errors = test_errors + 1;
                    end

                    if (pixel_out !== expected_pixel[7:0]) begin
                        $display("ERROR: AC pixel %0d expected %0d, got %0d",
                                 received, expected_pixel, pixel_out);
                        errors = errors + 1;
                        test_errors = test_errors + 1;
                    end

                    received = received + 1;
                end
            end

            if (test_errors == 0)
                $display("PASSED: horizontal AC coefficient produced the expected rows");
        end
    endtask

    initial begin
        clk = 0;
        reset = 1;
        start = 0;
        valid_in = 0;
        coeff_in = 0;
        quant_in = 0;
        errors = 0;

        $dumpfile("jpeg_decoder.vcd");
        $dumpvars(0, jpeg_decoder_tb);

        repeat (3)
            @(negedge clk);
        reset = 0;

        // All-zero frequency data becomes a flat mid-gray block.
        send_dc_block(0, 1, 128);

        // Dequantized DC value 80 gives a spatial value of 10, then +128.
        send_dc_block(10, 8, 138);

        // Negative DC data checks signed arithmetic and the level shift.
        send_dc_block(-8, 8, 120);

        // This checks zigzag address 1 and changing pixels across each row.
        send_ac_block;

        if (errors == 0)
            $display("ALL TESTS PASSED");
        else
            $display("TESTS FAILED: %0d error(s)", errors);

        $finish;
    end

    initial begin
        #100000;
        $display("TESTS FAILED: simulation timeout");
        $finish;
    end

endmodule
