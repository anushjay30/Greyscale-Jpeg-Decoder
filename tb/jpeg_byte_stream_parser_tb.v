`timescale 1ns/1ps

module jpeg_byte_stream_parser_tb;

    reg clk;
    reg reset;
    reg [7:0] byte_in;
    reg byte_valid;

    wire byte_ready;
    wire [15:0] image_width;
    wire [15:0] image_height;
    wire header_valid;
    wire quant_write;
    wire [5:0] quant_address;
    wire [7:0] quant_value;
    wire bit_out;
    wire bit_valid_out;
    wire scan_start;
    wire restart_marker;
    wire frame_done;
    wire error;

    reg [7:0] stream [0:127];
    integer stream_length;
    integer stream_index;

    reg [127:0] captured_bits;
    integer bit_count;
    integer quant_writes_seen;
    integer restart_count;
    integer errors;
    integer i;

    jpeg_byte_stream_parser dut (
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
        .bit_ready_in(1'b1),
        .scan_start(scan_start),
        .restart_marker(restart_marker),
        .frame_done(frame_done),
        .error(error)
    );

    always #5 clk = ~clk;

    // Feeds the byte stream in, honoring byte_ready.
    always @(negedge clk) begin
        if (!reset && byte_ready && (stream_index < stream_length)) begin
            byte_in <= stream[stream_index];
            byte_valid <= 1;
            stream_index <= stream_index + 1;
        end else begin
            byte_valid <= 0;
        end
    end

    // Captures every bit the parser emits from the entropy-coded data.
    always @(negedge clk) begin
        if (!reset && bit_valid_out) begin
            captured_bits[bit_count] <= bit_out;
            bit_count <= bit_count + 1;
        end

        if (!reset && restart_marker)
            restart_count <= restart_count + 1;

        if (!reset && quant_write)
            quant_writes_seen <= quant_writes_seen + 1;
    end

    task build_stream;
        begin
            stream_length = 0;

            // SOI
            stream[stream_length] = 8'hFF; stream_length = stream_length + 1;
            stream[stream_length] = 8'hD8; stream_length = stream_length + 1;

            // DQT: length 0x0043 (2 + 1 id byte + 64 values), all values 1.
            stream[stream_length] = 8'hFF; stream_length = stream_length + 1;
            stream[stream_length] = 8'hDB; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;
            stream[stream_length] = 8'h43; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;
            for (i = 0; i < 64; i = i + 1) begin
                stream[stream_length] = 8'h01;
                stream_length = stream_length + 1;
            end

            // SOF0: length 0x000B, precision 8, height 8, width 8, 1 component.
            stream[stream_length] = 8'hFF; stream_length = stream_length + 1;
            stream[stream_length] = 8'hC0; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;
            stream[stream_length] = 8'h0B; stream_length = stream_length + 1;
            stream[stream_length] = 8'h08; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;
            stream[stream_length] = 8'h08; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;
            stream[stream_length] = 8'h08; stream_length = stream_length + 1;
            stream[stream_length] = 8'h01; stream_length = stream_length + 1;
            stream[stream_length] = 8'h01; stream_length = stream_length + 1;
            stream[stream_length] = 8'h11; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;

            // DHT: length 0x0005 with 3 arbitrary bytes; must be skipped
            // untouched since only the standard tables are supported.
            stream[stream_length] = 8'hFF; stream_length = stream_length + 1;
            stream[stream_length] = 8'hC4; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;
            stream[stream_length] = 8'h05; stream_length = stream_length + 1;
            stream[stream_length] = 8'hDE; stream_length = stream_length + 1;
            stream[stream_length] = 8'hAD; stream_length = stream_length + 1;
            stream[stream_length] = 8'hBE; stream_length = stream_length + 1;

            // SOS: length 0x0008, 1 component, table selectors 0,
            // spectral range 0-63, no successive approximation.
            stream[stream_length] = 8'hFF; stream_length = stream_length + 1;
            stream[stream_length] = 8'hDA; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;
            stream[stream_length] = 8'h08; stream_length = stream_length + 1;
            stream[stream_length] = 8'h01; stream_length = stream_length + 1;
            stream[stream_length] = 8'h01; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;
            stream[stream_length] = 8'h3F; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;

            // Entropy data: a plain byte, an FF00-stuffed literal 0xFF byte,
            // a restart marker, another plain byte, then EOI.
            stream[stream_length] = 8'hA5; stream_length = stream_length + 1;
            stream[stream_length] = 8'hFF; stream_length = stream_length + 1;
            stream[stream_length] = 8'h00; stream_length = stream_length + 1;
            stream[stream_length] = 8'hFF; stream_length = stream_length + 1;
            stream[stream_length] = 8'hD0; stream_length = stream_length + 1;
            stream[stream_length] = 8'h3C; stream_length = stream_length + 1;
            stream[stream_length] = 8'hFF; stream_length = stream_length + 1;
            stream[stream_length] = 8'hD9; stream_length = stream_length + 1;
        end
    endtask

    initial begin
        clk = 0;
        reset = 1;
        byte_in = 0;
        byte_valid = 0;
        stream_index = 0;
        stream_length = 0;
        bit_count = 0;
        captured_bits = 0;
        quant_writes_seen = 0;
        restart_count = 0;
        errors = 0;

        $dumpfile("jpeg_byte_stream_parser.vcd");
        $dumpvars(0, jpeg_byte_stream_parser_tb);

        build_stream;

        repeat (3)
            @(negedge clk);
        reset = 0;

        wait (frame_done);
        @(negedge clk);

        if (image_width !== 16'd8) begin
            $display("ERROR: expected width 8, got %0d", image_width);
            errors = errors + 1;
        end

        if (image_height !== 16'd8) begin
            $display("ERROR: expected height 8, got %0d", image_height);
            errors = errors + 1;
        end

        if (quant_writes_seen !== 64) begin
            $display("ERROR: expected 64 quantization writes, got %0d",
                     quant_writes_seen);
            errors = errors + 1;
        end

        if (restart_count !== 1) begin
            $display("ERROR: expected 1 restart marker, got %0d", restart_count);
            errors = errors + 1;
        end

        // captured_bits[0] holds the first bit received, so as a vector
        // (index 23 downto 0) the bytes read out most-recent-first:
        // 3C = 00111100, stuffed FF = 11111111, A5 = 10100101.
        if (bit_count !== 24) begin
            $display("ERROR: expected 24 entropy bits, got %0d", bit_count);
            errors = errors + 1;
        end else if (captured_bits[23:0] !== 24'b001111001111111110100101) begin
            $display("ERROR: entropy bit stream mismatch, got %b",
                     captured_bits[23:0]);
            errors = errors + 1;
        end

        if (error) begin
            $display("ERROR: parser reported an unexpected error");
            errors = errors + 1;
        end

        if (errors == 0)
            $display("ALL BYTE STREAM PARSER TESTS PASSED");
        else
            $display("BYTE STREAM PARSER TESTS FAILED: %0d error(s)", errors);

        $finish;
    end

    initial begin
        #100000;
        $display("BYTE STREAM PARSER TESTS FAILED: simulation timeout");
        $finish;
    end

endmodule
