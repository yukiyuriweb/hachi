#!/usr/bin/env python3
"""Writes a minimal iNES ROM that sets the backdrop color and loops forever."""
import struct
import sys


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit("Usage: make-test-rom.py <out.nes>")

    prg = bytearray(16384)
    chr_rom = bytearray(8192)

    # Reset handler at $C000:
    #   SEI; CLD; LDX #$FF; TXS
    #   LDA #$3F; STA $2006; LDA #$00; STA $2006
    #   LDA #$21; STA $2007  (sky blue backdrop)
    #   JMP *
    code = bytes([
        0x78, 0xD8, 0xA2, 0xFF, 0x9A,
        0xA9, 0x3F, 0x8D, 0x06, 0x20,
        0xA9, 0x00, 0x8D, 0x06, 0x20,
        0xA9, 0x21, 0x8D, 0x07, 0x20,
        0x4C, 0x14, 0xC0,
    ])
    prg[:len(code)] = code
    # NMI/RESET/IRQ vectors at $FFFA-$FFFF
    struct.pack_into("<HHH", prg, 0x3FFA, 0xC000, 0xC000, 0xC000)

    header = b"NES\x1A" + bytes([1, 1, 0, 0]) + bytes(8)
    with open(sys.argv[1], "wb") as f:
        f.write(header + prg + chr_rom)


if __name__ == "__main__":
    main()
