#!/usr/bin/env python3
"""Rewrite LC_ID_DYLIB/LC_LOAD_DYLIB path strings in-place in a thin arm64 Mach-O.

Two modes:
  fix_install_names.py <file> OLD=>NEW [OLD=>NEW ...]
      Exact-string replacement (original behavior).
  fix_install_names.py --auto-rpath <file> [name1 name2 ...]
      Rewrites any ABSOLUTE dependency path whose basename is in the given
      set (or, with no names given, any absolute path under a "Frameworks/"
      directory component) to "@rpath/<basename>", without needing to know
      the exact embedded path in advance. Use this one in automation --
      the exact-string mode is fragile to wherever the FreeRDP checkout
      happened to live at build time.
"""
import struct
import sys

LC_ID_DYLIB = 0xD
LC_LOAD_DYLIB = 0xC
LC_LOAD_WEAK_DYLIB = 0x18 | 0x80000000
LC_REEXPORT_DYLIB = 0x1F | 0x80000000

DYLIB_LCS = {LC_ID_DYLIB, LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB}


def patch(path, replacements=None, auto_rpath_names=None):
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
                new_value = None
                if replacements is not None and current in replacements:
                    new_value = replacements[current]
                elif auto_rpath_names is not None and current.startswith("/"):
                    basename = current.rsplit("/", 1)[-1]
                    if (not auto_rpath_names and "/Frameworks/" in current) or (
                        auto_rpath_names and basename in auto_rpath_names
                    ):
                        new_value = f"@rpath/{basename}"
                if new_value is not None:
                    new = new_value.encode() + b"\x00"
                    if len(new) > len(raw):
                        raise SystemExit(f"{path}: replacement too long for {current!r}")
                    new = new + b"\x00" * (len(raw) - len(new))
                    data[str_start:str_end] = new
                    changed += 1
                    print(f"{path}: {current} -> {new_value}")
            off += cmdsize
        if changed:
            f.seek(0)
            f.write(data)
        return changed


if __name__ == "__main__":
    args = sys.argv[1:]
    if args and args[0] == "--auto-rpath":
        target = args[1]
        names = set(args[2:])
        n = patch(target, auto_rpath_names=names)
    else:
        target = args[0]
        repl = {}
        for p in args[1:]:
            old, new = p.split("=>")
            repl[old] = new
        n = patch(target, replacements=repl)
    print(f"{target}: {n} load command(s) patched")
