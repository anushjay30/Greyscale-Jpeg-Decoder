`timescale 1ns/1ps

module jpeg_file_decoder_tb;

    reg clk;
    reg reset;
    reg [7:0] byte_in;
    reg byte_valid;

    wire byte_ready;
    wire [15:0] image_width;
    wire [15:0] image_height;
    wire [7:0] pixel_out;
    wire [15:0] pixel_x;
    wire [15:0] pixel_y;
    wire pixel_valid;
    wire frame_done;
    wire error;

    reg [7:0] file_data [0:511];
    integer file_bytes;
    integer file_index;
    integer fd;

    integer pixels_seen;
    integer errors;
    integer test_errors;

    jpeg_file_decoder dut (
        .clk(clk),
        .reset(reset),
        .byte_in(byte_in),
        .byte_valid(byte_valid),
        .byte_ready(byte_ready),
        .image_width(image_width),
        .image_height(image_height),
        .pixel_out(pixel_out),
        .pixel_x(pixel_x),
        .pixel_y(pixel_y),
        .pixel_valid(pixel_valid),
        .frame_done(frame_done),
        .error(error),
        .busy()
    );

    always #5 clk = ~clk;

    always @(negedge clk) begin
        if (!reset && byte_ready && (file_index < file_bytes)) begin
            byte_in <= file_data[file_index];
            byte_valid <= 1;
            file_index <= file_index + 1;
        end else begin
            byte_valid <= 0;
        end
    end

    task load_file;
        input [255:0] path;
        integer i;
        begin
            for (i = 0; i < 512; i = i + 1)
                file_data[i] = 0;

            fd = $fopen(path, "rb");
            file_bytes = $fread(file_data, fd);
            $fclose(fd);
            file_index = 0;
        end
    endtask

    task run_flat_block_test;
        input [255:0] path;
        input [15:0] expected_width;
        input [15:0] expected_height;
        input [7:0]  left_value;
        input [7:0]  right_value;
        input [15:0] split_x;
        begin
            load_file(path);

            reset = 1;
            repeat (3) @(negedge clk);
            reset = 0;

            pixels_seen = 0;
            test_errors = 0;

            while (!frame_done) begin
                @(negedge clk);

                if (pixel_valid) begin
                    if ((pixel_x < split_x) && (pixel_out !== left_value)) begin
                        $display("ERROR: pixel (%0d,%0d) expected %0d, got %0d",
                                 pixel_x, pixel_y, left_value, pixel_out);
                        errors = errors + 1;
                        test_errors = test_errors + 1;
                    end else if ((pixel_x >= split_x) && (pixel_out !== right_value)) begin
                        $display("ERROR: pixel (%0d,%0d) expected %0d, got %0d",
                                 pixel_x, pixel_y, right_value, pixel_out);
                        errors = errors + 1;
                        test_errors = test_errors + 1;
                    end

                    pixels_seen = pixels_seen + 1;
                end

                if (error) begin
                    $display("ERROR: file decoder reported an error");
                    errors = errors + 1;
                    test_errors = test_errors + 1;
                end
            end

            @(negedge clk);

            if (image_width !== expected_width) begin
                $display("ERROR: expected width %0d, got %0d",
                         expected_width, image_width);
                errors = errors + 1;
                test_errors = test_errors + 1;
            end

            if (image_height !== expected_height) begin
                $display("ERROR: expected height %0d, got %0d",
                         expected_height, image_height);
                errors = errors + 1;
                test_errors = test_errors + 1;
            end

            if (pixels_seen !== (expected_width * expected_height)) begin
                $display("ERROR: expected %0d pixels, got %0d",
                         expected_width * expected_height, pixels_seen);
                errors = errors + 1;
                test_errors = test_errors + 1;
            end

            if (test_errors == 0)
                $display("PASSED: %s decoded correctly", path);
        end
    endtask

    initial begin
        clk = 0;
        reset = 1;
        byte_in = 0;
        byte_valid = 0;
        file_bytes = 0;
        file_index = 0;
        errors = 0;

        $dumpfile("jpeg_file_decoder.vcd");
        $dumpvars(0, jpeg_file_decoder_tb);

        // Flat 8x8 image: every pixel is 128, so both "sides" match.
        run_flat_block_test("test_images/gray_8x8.jpg", 16'd8, 16'd8,
                             8'd128, 8'd128, 16'd8);

        // 16x8 image: left 8x8 block is 100, right 8x8 block is 180.
        run_flat_block_test("test_images/gray_16x8.jpg", 16'd16, 16'd8,
                             8'd100, 8'd180, 16'd8);

        if (errors == 0)
            $display("ALL FILE DECODER TESTS PASSED");
        else
            $display("FILE DECODER TESTS FAILED: %0d error(s)", errors);

        $finish;
    end

    initial begin
        #200000;
        $display("FILE DECODER TESTS FAILED: simulation timeout");
        $finish;
    end

endmodule
