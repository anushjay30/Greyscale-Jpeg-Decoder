"""Compares two ASCII (P2) PGM images pixel by pixel and reports error
stats. This is an offline verification aid only -- the JPEG decoder itself
is Verilog, and normal test runs use only Icarus Verilog and vvp.

Usage:
    python tools/compare_pgm.py <verilog.pgm> <reference.pgm>
"""

import sys


def read_pgm(path):
    with open(path, "r") as f:
        tokens = f.read().split()

    if tokens[0] != "P2":
        raise ValueError(f"{path}: not an ASCII (P2) PGM file")

    width = int(tokens[1])
    height = int(tokens[2])
    max_value = int(tokens[3])
    pixels = [int(v) for v in tokens[4:4 + (width * height)]]

    if len(pixels) != width * height:
        raise ValueError(
            f"{path}: expected {width * height} pixels, found {len(pixels)}"
        )

    return width, height, max_value, pixels


def compare(path_a, path_b):
    width_a, height_a, max_a, pixels_a = read_pgm(path_a)
    width_b, height_b, max_b, pixels_b = read_pgm(path_b)

    if (width_a, height_a) != (width_b, height_b):
        raise ValueError(
            f"size mismatch: {path_a} is {width_a}x{height_a}, "
            f"{path_b} is {width_b}x{height_b}"
        )

    total = len(pixels_a)
    exact_matches = 0
    over_1 = 0
    over_2 = 0
    max_error = 0
    sum_error = 0

    for a, b in zip(pixels_a, pixels_b):
        error = abs(a - b)
        if error == 0:
            exact_matches += 1
        if error > 1:
            over_1 += 1
        if error > 2:
            over_2 += 1
        if error > max_error:
            max_error = error
        sum_error += error

    mean_error = sum_error / total

    print(f"Comparing {path_a} against {path_b}")
    print(f"  image size            : {width_a}x{height_a}")
    print(f"  total pixels           : {total}")
    print(f"  exact matches          : {exact_matches}")
    print(f"  max absolute error     : {max_error}")
    print(f"  mean absolute error    : {mean_error:.4f}")
    print(f"  pixels differing by >1 : {over_1}")
    print(f"  pixels differing by >2 : {over_2}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print("usage: python tools/compare_pgm.py <verilog.pgm> <reference.pgm>")
        sys.exit(1)

    compare(sys.argv[1], sys.argv[2])
