SIMULATOR = iverilog
RUNNER = vvp
PYTHON = python

RTL = rtl/zigzag_reorder.v \
      rtl/idct_2d.v \
      rtl/jpeg_decoder.v \
      rtl/standard_huffman_decoder.v \
      rtl/jpeg_entropy_decoder.v \
      rtl/jpeg_pipeline.v \
      rtl/jpeg_byte_stream_parser.v \
      rtl/jpeg_file_decoder.v

BLOCK_TESTBENCH = tb/jpeg_decoder_tb.v
ENTROPY_TESTBENCH = tb/jpeg_entropy_decoder_tb.v
PIPELINE_TESTBENCH = tb/jpeg_pipeline_tb.v
PARSER_TESTBENCH = tb/jpeg_byte_stream_parser_tb.v
FILE_TESTBENCH = tb/jpeg_file_decoder_tb.v
VISUALIZE_TESTBENCH = tb/jpeg_visualize_tb.v

.PHONY: all test visualize compare wave clean

all: test

test:
	mkdir -p build
	$(SIMULATOR) -g2012 -Wall -s jpeg_decoder_tb \
		-o build/jpeg_decoder_tb.out $(RTL) $(BLOCK_TESTBENCH)
	$(RUNNER) build/jpeg_decoder_tb.out
	$(SIMULATOR) -g2012 -Wall -s jpeg_entropy_decoder_tb \
		-o build/jpeg_entropy_decoder_tb.out $(RTL) $(ENTROPY_TESTBENCH)
	$(RUNNER) build/jpeg_entropy_decoder_tb.out
	$(SIMULATOR) -g2012 -Wall -s jpeg_pipeline_tb \
		-o build/jpeg_pipeline_tb.out $(RTL) $(PIPELINE_TESTBENCH)
	$(RUNNER) build/jpeg_pipeline_tb.out
	$(SIMULATOR) -g2012 -Wall -s jpeg_byte_stream_parser_tb \
		-o build/jpeg_byte_stream_parser_tb.out $(RTL) $(PARSER_TESTBENCH)
	$(RUNNER) build/jpeg_byte_stream_parser_tb.out
	$(SIMULATOR) -g2012 -Wall -s jpeg_file_decoder_tb \
		-o build/jpeg_file_decoder_tb.out $(RTL) $(FILE_TESTBENCH)
	$(RUNNER) build/jpeg_file_decoder_tb.out

visualize:
	mkdir -p build
	mkdir -p output
	$(SIMULATOR) -g2012 -Wall -s jpeg_visualize_tb \
		-o build/jpeg_visualize_tb.out $(RTL) $(VISUALIZE_TESTBENCH)
	$(RUNNER) build/jpeg_visualize_tb.out

# Compares the Verilog-decoded detailed image against the trusted
# Pillow/libjpeg reference. Python is only a verification aid here; the
# decoder itself is the Verilog run by `visualize`, above.
compare: visualize
	$(PYTHON) tools/compare_pgm.py \
		output/decompressed_detailed.pgm output/reference_detailed.pgm

wave: test
	gtkwave jpeg_pipeline.vcd

clean:
	rm -rf build *.vcd
	rm -f output/decompressed_*.pgm
