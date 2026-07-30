# JPEG Decoder in Verilog

A synthesizable baseline grayscale JPEG decoder written in plain Verilog,
verified against a trusted software decoder (Pillow/libjpeg).

```text
compressed JPEG bytes
    -> parses the JPEG structure (markers, dimensions, quant table)
    -> Huffman-decodes the scan data
    -> reconstructs DC/AC coefficients
    -> zigzag reorders and dequantizes them
    -> runs a fixed-point 2D IDCT
    -> outputs reconstructed grayscale pixels
```

The RTL under `rtl/` is the hardware: it consumes a JPEG byte stream and
produces a pixel stream (`pixel_out`, `pixel_x`, `pixel_y`, `pixel_valid`).
Everything that touches a file — reading `.jpg` bytes in, writing `.pgm`
images out, comparing against a reference decoder — lives in `tb/` and
`tools/` and runs only in simulation; none of it is synthesizable and none
of it is required for the decoder itself to work.

## Features

- Parses SOI, DQT, SOF0, DHT, SOS, and EOI markers
- Reads image width and height from the SOF0 segment
- Loads a quantization table from the DQT segment
- Skips APPn/COM/DRI/DHT segments it does not need
- Removes `0xFF00` byte stuffing from the entropy-coded data
- Detects restart markers and resets the DC predictor on them
- Decodes the standard baseline JPEG luminance DC and AC Huffman tables
- Reconstructs signed JPEG coefficient amplitudes with DC prediction
- Expands AC zero runs and end-of-block symbols
- Dequantizes and zigzag-reorders coefficients into an 8x8 matrix
- Performs a fixed-point two-dimensional IDCT
- Adds the JPEG level shift of 128 and clamps pixels to 0-255
- Automatically sequences every 8x8 block in the image and reports each
  pixel's absolute `(x, y)` position
- Uses ready/valid-style control signals throughout

## Supported JPEG Subset

This is a baseline decoder, not a general-purpose one. It supports:

- Baseline (sequential DCT) JPEG only — no progressive, no arithmetic coding
- Grayscale (single-component) images only — no color/YCbCr
- Image width and height each a multiple of 8
- Standard, non-optimized Annex K luminance Huffman tables (see
  [Current Limitations](#current-limitations) for why custom tables don't
  work yet)
- 8-bit sample precision, one quantization table

## Decoder Pipeline

```text
JPEG bytes
    |
    v
jpeg_byte_stream_parser (markers, DQT, SOF0, SOS, byte destuffing)
    |
    v
entropy-coded bits, one per cycle
    |
    v
standard_huffman_decoder
    |
    v
DC prediction and AC run-length expansion (jpeg_entropy_decoder)
    |
    v
64 quantized coefficients in zigzag order, per 8x8 block
    |
    v
dequantization and zigzag reorder (zigzag_reorder)
    |
    v
fixed-point 2D IDCT (idct_2d)
    |
    v
grayscale pixels, placed at their (x, y) position by jpeg_file_decoder
```

### Modules

**`standard_huffman_decoder`** reads one bit per accepted clock cycle and
matches it against the standard JPEG luminance DC or AC Huffman table,
outputting one decoded symbol.

**`jpeg_entropy_decoder`** controls the decoding of one complete 8x8 block:
decodes the DC category, reads and sign-extends the DC amplitude, adds the
DC difference to the previous block's predictor, decodes AC run/size
symbols, inserts zero runs, and zero-fills after end-of-block.
`predictor_reset` clears the stored DC predictor at the start of a scan or
restart interval.

**`jpeg_decoder`** accepts 64 coefficients and quantization values and
performs dequantization, zigzag reordering, the 2D IDCT, level shifting,
and pixel clamping.

**`jpeg_pipeline`** connects the entropy decoder to the block decoder to
turn one Huffman-coded 8x8 block into 64 pixels.

**`jpeg_byte_stream_parser`** walks a raw JPEG byte stream's markers:
captures width/height from SOF0, loads the quantization table from DQT,
skips segments it doesn't need (APPn, COM, DRI, DHT), and validates a
single-component frame and scan. Once SOS is parsed, it serializes the
entropy-coded data one bit at a time, removing `0xFF00` stuffing and
reporting restart markers and EOI. DHT segments are skipped rather than
loaded because `standard_huffman_decoder` only implements the fixed
Annex K tables.

**`jpeg_file_decoder`** is the top-level module. It instantiates
`jpeg_byte_stream_parser` and `jpeg_pipeline`, and adds a small
block-sequencing FSM that starts one 8x8 block after another in raster
order, applies `predictor_reset` on the first block and after each restart
marker, and translates each pixel's block-relative index into an absolute
`(x, y)` position across the whole image.

### Top-Level Interfaces

#### `jpeg_file_decoder` (whole-image decoding)

| Signal | Direction | Description |
| --- | --- | --- |
| `clk` | Input | System clock |
| `reset` | Input | Synchronous active-high reset |
| `byte_in` | Input | Next JPEG file byte |
| `byte_valid` | Input | Marks `byte_in` as valid |
| `byte_ready` | Output | Decoder is ready to accept a byte |
| `image_width` | Output | Image width in pixels, from SOF0 |
| `image_height` | Output | Image height in pixels, from SOF0 |
| `pixel_out` | Output | Decoded grayscale pixel |
| `pixel_x` | Output | Absolute pixel column |
| `pixel_y` | Output | Absolute pixel row |
| `pixel_valid` | Output | Marks `pixel_out`/`pixel_x`/`pixel_y` as valid |
| `frame_done` | Output | Pulses once every block has been decoded |
| `error` | Output | Set if the file or entropy data was invalid |
| `busy` | Output | The decoder has not finished the image |

#### `jpeg_pipeline` (single 8x8 block decoding)

| Signal | Direction | Description |
| --- | --- | --- |
| `clk` | Input | System clock |
| `reset` | Input | Synchronous active-high reset |
| `start` | Input | Starts one encoded 8x8 block |
| `predictor_reset` | Input | Clears the stored DC predictor |
| `bit_in` | Input | Next Huffman or amplitude bit |
| `bit_valid` | Input | Marks `bit_in` as valid |
| `bit_ready` | Output | Pipeline is ready to accept a bit |
| `quant_write` | Input | Writes one quantization-table entry |
| `quant_address` | Input | Quantization-table zigzag index |
| `quant_value` | Input | Quantization value being written |
| `pixel_out` | Output | Decoded grayscale pixel |
| `pixel_index` | Output | Row-major pixel position from 0 to 63 |
| `pixel_valid` | Output | Marks `pixel_out` as valid |
| `done` | Output | Pulses with the final pixel |
| `error` | Output | Pulses when the entropy data is invalid |
| `busy` | Output | A block is being decoded |

## Project Structure

```text
jpeg-decoder-verilog/
├── rtl/                      synthesizable decoder hardware
│   ├── standard_huffman_decoder.v
│   ├── jpeg_entropy_decoder.v
│   ├── zigzag_reorder.v
│   ├── idct_2d.v
│   ├── jpeg_decoder.v
│   ├── jpeg_pipeline.v
│   ├── jpeg_byte_stream_parser.v
│   └── jpeg_file_decoder.v
├── tb/                       simulation-only testbenches
│   ├── jpeg_entropy_decoder_tb.v
│   ├── jpeg_decoder_tb.v
│   ├── jpeg_pipeline_tb.v
│   ├── jpeg_byte_stream_parser_tb.v
│   ├── jpeg_file_decoder_tb.v
│   └── jpeg_visualize_tb.v   decodes real .jpg files and writes .pgm images
├── test_images/               committed JPEG fixtures
│   ├── gray_8x8.jpg
│   ├── gray_16x8.jpg
│   ├── gray_pattern_32x32.jpg
│   └── gray_detailed_32x32.jpg
├── output/
│   ├── reference_detailed.pgm  trusted decode, committed fixture
│   └── decompressed_*.pgm      generated by jpeg_visualize_tb, gitignored
├── tools/
│   └── compare_pgm.py         offline verification aid (Python), not part
│                               of the decoder or the normal test flow
├── .gitignore
├── Makefile
└── README.md
```

## Requirements

- [Icarus Verilog](http://iverilog.icarus-lang.org/) (`iverilog` and `vvp`)
  — required to build and run everything under `rtl/` and `tb/`
- GTKWave — optional, only for inspecting `.vcd` waveforms
- Python 3 — optional, only for `tools/compare_pgm.py`; never required to
  build, test, or run the decoder itself
- A PGM-capable image viewer to look at the generated `.pgm` files — see
  [Viewing the Decompressed Image](#viewing-the-decompressed-image)

## Running the Tests

If you have Make (Linux/macOS/WSL):

```bash
make test       # 5 functional regression testbenches
make visualize  # decode test_images/*.jpg into output/*.pgm
make compare    # compare the detailed image against the trusted reference
```

On Windows PowerShell (no Make required), run each testbench directly from
the project root, since the testbenches read files under `test_images/`
and `output/` using paths relative to the current directory:

```powershell
New-Item -ItemType Directory -Force build | Out-Null

$RTL = "rtl/zigzag_reorder.v", "rtl/idct_2d.v", "rtl/jpeg_decoder.v", `
       "rtl/standard_huffman_decoder.v", "rtl/jpeg_entropy_decoder.v", "rtl/jpeg_pipeline.v", `
       "rtl/jpeg_byte_stream_parser.v", "rtl/jpeg_file_decoder.v"

iverilog -g2012 -Wall -s jpeg_decoder_tb -o build/jpeg_decoder_tb.out $RTL tb/jpeg_decoder_tb.v
vvp build/jpeg_decoder_tb.out

iverilog -g2012 -Wall -s jpeg_entropy_decoder_tb -o build/jpeg_entropy_decoder_tb.out $RTL tb/jpeg_entropy_decoder_tb.v
vvp build/jpeg_entropy_decoder_tb.out

iverilog -g2012 -Wall -s jpeg_pipeline_tb -o build/jpeg_pipeline_tb.out $RTL tb/jpeg_pipeline_tb.v
vvp build/jpeg_pipeline_tb.out

iverilog -g2012 -Wall -s jpeg_byte_stream_parser_tb -o build/jpeg_byte_stream_parser_tb.out $RTL tb/jpeg_byte_stream_parser_tb.v
vvp build/jpeg_byte_stream_parser_tb.out

iverilog -g2012 -Wall -s jpeg_file_decoder_tb -o build/jpeg_file_decoder_tb.out $RTL tb/jpeg_file_decoder_tb.v
vvp build/jpeg_file_decoder_tb.out
```

Each testbench prints `ALL ... TESTS PASSED` (or a description of exactly
what failed) and exits. The suite verifies:

- The dequantization, zigzag, and IDCT block core (`jpeg_decoder_tb`)
- Positive and negative DC differences, DC prediction across blocks,
  predictor reset, AC decoding, AC zero-run expansion, end-of-block zero
  filling, and coefficient ordering (`jpeg_entropy_decoder_tb`)
- The complete Huffman-to-pixel pipeline for one block (`jpeg_pipeline_tb`)
- Marker parsing, DQT loading, DHT skipping, `0xFF00` destuffing, and
  restart-marker detection against a synthetic byte stream
  (`jpeg_byte_stream_parser_tb`)
- Full end-to-end decoding of the real `.jpg` files in `test_images/`,
  including correct multi-block placement for the 16x8 image
  (`jpeg_file_decoder_tb`)

To open a waveform (after running the corresponding testbench):

```bash
gtkwave jpeg_pipeline.vcd
gtkwave jpeg_file_decoder.vcd
```

## Viewing the Decompressed Image

`tb/jpeg_visualize_tb.v` is a separate, simulation-only testbench that
decodes every `.jpg` file in `test_images/` with `jpeg_file_decoder` and
writes each result out as a plain ASCII PGM (`P2`) grayscale image. It is
not part of the regression tests above and does not change any
synthesizable module — it only calls `$fwrite` on the pixels that
`jpeg_file_decoder` already produces.

```powershell
New-Item -ItemType Directory -Force build | Out-Null
New-Item -ItemType Directory -Force output | Out-Null

$RTL = "rtl/zigzag_reorder.v", "rtl/idct_2d.v", "rtl/jpeg_decoder.v", `
       "rtl/standard_huffman_decoder.v", "rtl/jpeg_entropy_decoder.v", "rtl/jpeg_pipeline.v", `
       "rtl/jpeg_byte_stream_parser.v", "rtl/jpeg_file_decoder.v"

iverilog -g2012 -Wall -s jpeg_visualize_tb -o build/jpeg_visualize_tb.out $RTL tb/jpeg_visualize_tb.v
vvp build/jpeg_visualize_tb.out
```

This writes `output/decompressed_8x8.pgm`, `output/decompressed_16x8.pgm`,
`output/decompressed_demo.pgm`, and `output/decompressed_detailed.pgm`. The
input to each is a compressed `.jpg` file; the output `.pgm` file holds the
raw grayscale pixel values reconstructed by the Verilog decoder itself, one
integer per pixel, nothing else.

To open a `.pgm` file: Windows Photos does not support it. VS Code can open
it directly if you install a PGM/PBM/PPM image-viewer extension (search the
Extensions panel for "PGM" or "PPM/PGM viewer"). GIMP and most Linux image
viewers also open PGM natively. Converting to PNG is not required to prove
the decoder works — the `.pgm` file is already a complete, valid image.

## Trusted-Reference Verification

The flat-block test images prove block sequencing and exact pixel-level
correctness, but every one of their 8x8 blocks has zero AC coefficients —
the IDCT only ever reconstructs a constant. They can't tell you whether
zigzag reordering, dequantization, or the IDCT itself are correct for a
block with real high-frequency content.

`test_images/gray_detailed_32x32.jpg` fixes that: a 32x32 image with a
diagonal brightness gradient and an overlaid circle, so all 16 of its 8x8
blocks contain multiple gray levels and produce nonzero AC coefficients
after quantization. Decoding it exercises Huffman AC decoding, zero-run
expansion, zigzag reordering, dequantization, and the fixed-point IDCT far
more thoroughly than a flat block ever could.

Because JPEG is lossy, the comparison is:

```text
Verilog-decoded pixels (from jpeg_file_decoder)
        vs.
libjpeg/Pillow-decoded pixels (from the SAME compressed .jpg file)
```

not against the pre-compression source image — that would mix JPEG's own
compression loss into the decoder-error measurement.

`output/reference_detailed.pgm` is committed to the repo: it was produced
once, offline, by opening `gray_detailed_32x32.jpg` with Pillow and writing
its decoded pixels out as a plain PGM. It only needs to be regenerated if
`gray_detailed_32x32.jpg` itself changes, and doing so is a Python-only,
one-off step — never part of the normal Verilog test flow.

Run the visualization step above to produce
`output/decompressed_detailed.pgm`, then compare:

```powershell
python tools/compare_pgm.py output/decompressed_detailed.pgm output/reference_detailed.pgm
```

`tools/compare_pgm.py` reports total pixels, exact-match count, maximum
absolute error, mean absolute error, and how many pixels differ by more
than 1 or more than 2. It is a small, dependency-free (standard library
only) script — an offline verification aid, not part of the hardware.

## Results

Measured by comparing `output/decompressed_detailed.pgm` (Verilog) against
`output/reference_detailed.pgm` (Pillow/libjpeg), both decoded from the
same `gray_detailed_32x32.jpg`:

| Metric                          | Result |
| -------------------------------- | -----: |
| Pixels compared                  |  1,024 |
| Exact matches                    |  1,007 |
| Exact-match rate                 |  98.3% |
| Maximum absolute error           |      1 |
| Mean absolute error              | 0.0166 |
| Pixels differing by more than 1  |      0 |

A maximum error of 1 is expected, not a bug: this decoder's fixed-point
IDCT and libjpeg's IDCT are independent integer approximations of the same
real-valued math, and can round a value sitting exactly on a `.5` boundary
in opposite directions. If the comparison ever showed errors larger than a
couple of levels, or errors concentrated in a structured pattern (a whole
row, block, or bit position), that would point at a real bug in
dequantization, zigzag ordering, or the IDCT rather than rounding.

The three flat-block test images (`gray_8x8.jpg`, `gray_16x8.jpg`,
`gray_pattern_32x32.jpg`) have zero AC coefficients by construction, so
their expected output is known exactly and is checked for an exact
pixel-for-pixel match by `jpeg_file_decoder_tb`, not a tolerance.

## Current Limitations

- Grayscale (single-component) images only; SOF0/SOS with more than one
  component are rejected with `error`. No YCbCr or color decoding.
- Image width and height must each be a multiple of 8 (no edge-block
  padding for partial blocks).
- Custom Huffman tables from DHT segments are not loaded; the entropy
  decoder always uses the fixed standard tables, so source JPEGs must be
  encoded with the default (non-optimized) Huffman tables, as most baseline
  encoders produce unless told to optimize.
- No progressive JPEG, arithmetic coding, or 16-bit quantization precision.
- Not synthesized or timed on real hardware — verified in simulation only.

## Possible Future Improvements

- YCbCr color decoding: chroma component parsing in the byte-stream parser
  plus a YCbCr-to-RGB conversion stage after the existing pipeline
- Loading custom Huffman tables from DHT segments instead of the fixed
  standard tables
- Supporting image dimensions that aren't multiples of 8
- FPGA synthesis and timing closure on real hardware
