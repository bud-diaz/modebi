#!/usr/bin/env python3
"""Rewrite LC_ID_DYLIB/LC_LOAD_DYLIB path strings in-place in a thin arm64 Mach-O."""
import struct
import sys

LC_ID_DYLIB = 0xD
LC_LOAD_DYLIB = 0xC
LC_LOAD_WEAK_DYLIB = 0x18 | 0x80000000
LC_REEXPORT_DYLIB = 0x1F | 0x80000000

DYLIB_LCS = {LC_ID_DYLIB, LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB}


def patch(path, replacements):
    with open(path, "r+b") as f:
        data = bytearray(f.read())
        magic = struct.unpack_from("<I", data, 0)[0]
        if magic != 0xFEEDFACF:
            raise SystemExit(f"{path}: not a 64-bit thin Mach-O (magic={magic:#x})")
        ncmds, sizeofcmds = struct.unpack_from("<II", data, 16)
        off = 32
        changed = 0
        for _ in range(ncmds):
            cmd, cmdsize = struct.unpack_from("<II", data, off)
            if cmd in DYLIB_LCS:
                name_off = struct.unpack_from("<I", data, off + 8)[0]
                str_start = off + name_off
                str_end = off + cmdsize
                raw = bytes(data[str_start:str_end])
                current = raw.split(b"\x00", 1)[0].decode()
                if current in replacements:
                    new = replacements[current].encode() + b"\x00"
                    if len(new) > len(raw):
                        raise SystemExit(f"{path}: replacement too long for {current!r}")
                    new = new + b"\x00" * (len(raw) - len(new))
                    data[str_start:str_end] = new
                    changed += 1
                    print(f"{path}: {current} -> {replacements[current]}")
            off += cmdsize
        if changed:
            f.seek(0)
            f.write(data)
        return changed


if __name__ == "__main__":
    target = sys.argv[1]
    pairs = sys.argv[2:]
    repl = {}
    for p in pairs:
        old, new = p.split("=>")
        repl[old] = new
    n = patch(target, repl)
    print(f"{target}: {n} load command(s) patched")
