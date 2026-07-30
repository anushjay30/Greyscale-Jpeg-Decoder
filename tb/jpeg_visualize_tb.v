`timescale 1ns/1ps

// Decodes real JPEG files with jpeg_file_decoder and writes each result out
// as a plain ASCII PGM image so it can be opened and viewed. This is
// simulation-only visualization code; it does not touch any synthesizable
// module and is not part of the decoder hardware.
module jpeg_visualize_tb;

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

    // Sized well above the largest committed test JPEG (the detailed
    // 32x32 image, which has real AC data and runs ~1.1 KB) so a real
    // file never gets silently truncated.
    reg [7:0] file_data [0:4095];
    integer file_bytes;
    integer file_index;
    integer fd;

    // Largest supported demo image is 32x32; the buffer uses a fixed
    // 32-pixel row stride regardless of the actual image width.
    reg [7:0] pixel_buffer [0:1023];

    integer errors;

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
        input [511:0] path;
        integer i;
        begin
            for (i = 0; i < 4096; i = i + 1)
                file_data[i] = 0;

            fd = $fopen(path, "rb");
            file_bytes = $fread(file_data, fd);
            $fclose(fd);
            file_index = 0;
        end
    endtask

    task write_pgm;
        input [511:0] path;
        input integer width;
        input integer height;
        integer out_fd;
        integer x, y;
        begin
            out_fd = $fopen(path, "w");
            $fwrite(out_fd, "P2\n");
            $fwrite(out_fd, "%0d %0d\n", width, height);
            $fwrite(out_fd, "255\n");

            for (y = 0; y < height; y = y + 1) begin
                for (x = 0; x < width; x = x + 1)
                    $fwrite(out_fd, "%0d ", pixel_buffer[(y * 32) + x]);
                $fwrite(out_fd, "\n");
            end

            $fclose(out_fd);
            $display("PGM image written to %s", path);
        end
    endtask

    task decode_and_save;
        input [511:0] jpg_path;
        input [511:0] pgm_path;
        begin
            load_file(jpg_path);

            reset = 1;
            repeat (3) @(negedge clk);
            reset = 0;

            while (!frame_done) begin
                @(negedge clk);

                if (pixel_valid)
                    pixel_buffer[(pixel_y * 32) + pixel_x] = pixel_out;

                if (error) begin
                    $display("ERROR: decoder reported an error while decoding %s",
                             jpg_path);
                    errors = errors + 1;
                end
            end

            @(negedge clk);
            write_pgm(pgm_path, image_width, image_height);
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

        $dumpfile("jpeg_visualize.vcd");
        $dumpvars(0, jpeg_visualize_tb);

        decode_and_save("test_images/gray_8x8.jpg", "output/decompressed_8x8.pgm");
        decode_and_save("test_images/gray_16x8.jpg", "output/decompressed_16x8.pgm");
        decode_and_save("test_images/gray_pattern_32x32.jpg", "output/decompressed_demo.pgm");
        decode_and_save("test_images/gray_detailed_32x32.jpg", "output/decompressed_detailed.pgm");

        if (errors == 0)
            $display("VISUALIZATION COMPLETE: all images decoded and saved");
        else
            $display("VISUALIZATION FAILED: %0d error(s)", errors);

        $finish;
    end

    initial begin
        #500000;
        $display("VISUALIZATION FAILED: simulation timeout");
        $finish;
    end

endmodule
