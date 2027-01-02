"""Adds LC_LOAD_WEAK_DYLIB to an app's main executable, so iOS loads the
library at launch. Usage: inject_dylib.py <executable> <library path>"""
import struct
import sys

LC_LOAD_WEAK_DYLIB = 0x80000018


def slices(data):
    if data[:4] == b"\xca\xfe\xba\xbe":
        count = struct.unpack_from(">I", data, 4)[0]
        return [struct.unpack_from(">5I", data, 8 + 20 * i)[2] for i in range(count)]
    return [0]


def add(data, start, library):
    magic, _, _, _, count, size, _, _ = struct.unpack_from("<8I", data, start)
    assert magic == 0xFEEDFACF, "not a 64-bit Mach-O"
    name = library.encode() + b"\0"
    length = (24 + len(name) + 7) & ~7
    at = start + 32
    first = len(data)
    for _ in range(count):
        command, command_size = struct.unpack_from("<II", data, at)
        if command == 0x19:  # LC_SEGMENT_64: where does its first section start?
            sections = struct.unpack_from("<I", data, at + 64)[0]
            for s in range(sections):
                offset = struct.unpack_from("<I", data, at + 72 + 80 * s + 48)[0]
                if offset:
                    first = min(first, start + offset)
        at += command_size
    assert at == start + 32 + size
    assert at + length <= first and not any(data[at:at + length]), "no room for another load command"
    command = struct.pack("<6I", LC_LOAD_WEAK_DYLIB, length, 24, 2, 0, 0) + name
    data[at:at + length] = command.ljust(length, b"\0")
    struct.pack_into("<II", data, start + 16, count + 1, size + length)


path, library = sys.argv[1], sys.argv[2]
data = bytearray(open(path, "rb").read())
for start in slices(data):
    add(data, start, library)
open(path, "wb").write(data)
print("added", library, "to", path)
