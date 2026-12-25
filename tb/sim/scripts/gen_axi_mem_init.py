#!/usr/bin/env python3
"""Generate the AXI initial memory image used by svt_mem and the AXI scoreboard.

The file is in $readmemh format with one 32-bit (or data_width-bit) word per
line and @address directives for the two test regions:

    0x0000_1000 .. 0x0000_1FFF  (slave 0 / master 0 region)
    0x8000_1000 .. 0x8000_1FFF  (slave 1 / master 1 region)

The testbench loads this file into the AXI svt_mem instances and into the
scoreboard reference memory, so reads of addresses that were never written
return known initial values.
"""

import argparse
import random


REGIONS = [
    (0x00001000, 0x1000),
    (0x80001000, 0x1000),
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=1,
                        help="seed for the initial memory image")
    parser.add_argument("--out", default="axi_mem_init.txt",
                        help="output file path")
    parser.add_argument("--data-width", type=int, default=32,
                        help="memory word width in bits")
    args = parser.parse_args()

    if args.data_width not in (8, 16, 32, 64):
        raise SystemExit("unsupported data width: %d" % args.data_width)

    word_bytes = args.data_width // 8
    digits = word_bytes * 2
    rng = random.Random(args.seed)

    lines = []
    for base, size in REGIONS:
        lines.append("@%08x" % base)
        for _ in range(0, size, word_bytes):
            lines.append(("%0*x" % (digits, rng.getrandbits(args.data_width))))

    with open(args.out, "w") as fout:
        fout.write("\n".join(lines) + "\n")

    print("generated %s: seed=%d data_width=%d regions=%s"
          % (args.out, args.seed, args.data_width,
             ", ".join("0x%08x..0x%08x" % (b, b + s - 1)
                       for b, s in REGIONS)))


if __name__ == "__main__":
    main()
