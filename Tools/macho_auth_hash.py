#!/usr/bin/env python3
"""Reproduce SDAuthClient's NormalizedMachOExecutableSHA256 on the host.

The client hashes only file-backed __TEXT sections so that ad-hoc /
TrollStore signing (which rewrites __LINKEDIT and load-command fields)
cannot change the digest.  The licence service must register exactly this
value for a build, otherwise activation fails with BUILD_REJECTED.

Domain string is the client's own, plus a trailing NUL:
    b"SDAUTH-MACHO-TEXT-SECTIONS-V1\\0"

Usage:
    python3 Tools/macho_auth_hash.py Payload/EDGRuntime.app/EDGRuntime
    python3 Tools/macho_auth_hash.py --app path/to/App.app
"""
from __future__ import annotations

import hashlib
import struct
import sys
from pathlib import Path

MH_MAGIC_64 = 0xFEEDFACF
LH_MAGIC_64 = 0xCFFAEDFE
LC_SEGMENT_64 = 0x19
SEG_TEXT = b'__TEXT'
SECT_TEXT = b'__text'
HASH_DOMAIN = b'SDAUTH-MACHO-TEXT-SECTIONS-V1\x00'

MACH_HEADER_64 = struct.Struct('<IiiIIIII')          # magic cputype cpusubtype filetype ncmds sizeofcmds flags reserved
SEGMENT_64 = struct.Struct('<II16sQQQQiiII')
SECTION_64 = struct.Struct('<16s16sQQIIIIIIII')

ZEROFILL_TYPES = {0x1, 0xC, 0x12}                    # S_ZEROFILL, S_GB_ZEROFILL, S_THREAD_LOCAL_ZEROFILL


def fixed_name(raw: bytes) -> bytes:
    return raw.split(b'\0', 1)[0]


def normalize(path: Path) -> str:
    data = path.read_bytes()
    if len(data) < MACH_HEADER_64.size:
        raise SystemExit('file too small to be a Mach-O 64')
    magic, _, _, _, ncmds, sizeofcmds, _, _ = MACH_HEADER_64.unpack_from(data, 0)
    if magic in (LH_MAGIC_64,):
        magic = MH_MAGIC_64
    if magic != MH_MAGIC_64 or ncmds == 0 or ncmds > 4096:
        raise SystemExit('not a thin 64-bit Mach-O (fat binaries are rejected by the client)')
    if MACH_HEADER_64.size + sizeofcmds > len(data):
        raise SystemExit('sizeofcmds exceeds file size')

    digest = hashlib.sha256()
    digest.update(HASH_DOMAIN)

    offset = MACH_HEADER_64.size
    sections = 0
    text_segments = 0
    has_text_section = False
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from('<II', data, offset)
        if cmdsize < 8 or offset + cmdsize > len(data):
            raise SystemExit('corrupt load command at offset %d' % offset)
        if cmd == LC_SEGMENT_64:
            (_, _, segname_raw, vmaddr, vmsize, fileoff, filesize,
             maxprot, initprot, nsects, flags) = SEGMENT_64.unpack_from(data, offset)
            if SEGMENT_64.size + nsects * SECTION_64.size > cmdsize:
                raise SystemExit('segment section table exceeds cmdsize')
            if fixed_name(segname_raw) == SEG_TEXT:
                text_segments += 1
                if fileoff + filesize > len(data):
                    raise SystemExit('__TEXT segment exceeds file size')
                section_offset = offset + SEGMENT_64.size
                for _ in range(nsects):
                    (sect_raw, sseg_raw, addr, size, s_offset, align,
                     reloff, nreloc, s_flags, r1, r2, r3) = SECTION_64.unpack_from(data, section_offset)
                    section_offset += SECTION_64.size
                    if fixed_name(sseg_raw) != SEG_TEXT:
                        raise SystemExit('section outside __TEXT segment')
                    if size == 0 or (s_flags & 0xFF) in ZEROFILL_TYPES:
                        continue
                    if s_offset + size > len(data) or s_offset < fileoff or s_offset + size > fileoff + filesize:
                        raise SystemExit('section %r exceeds its segment' % fixed_name(sect_raw))
                    digest.update(segname_raw)
                    digest.update(sect_raw)
                    digest.update(struct.pack('<Q', size))
                    digest.update(data[s_offset:s_offset + size])
                    sections += 1
                    if fixed_name(sect_raw) == SECT_TEXT:
                        has_text_section = True
        offset += cmdsize

    if offset != MACH_HEADER_64.size + sizeofcmds:
        raise SystemExit('load command walk did not consume sizeofcmds')
    if text_segments != 1 or not has_text_section or sections == 0:
        raise SystemExit('unexpected __TEXT layout (segments=%d sections=%d)' % (text_segments, sections))
    digest.update(struct.pack('<I', sections))
    return digest.hexdigest()


def main() -> int:
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        return 2
    if args[0] == '--app':
        app = Path(args[1])
        info = app / 'Info.plist'
        exe = None
        if info.exists():
            import plistlib
            exe = plistlib.loads(info.read_bytes()).get('CFBundleExecutable')
        exe = exe or app.stem
        target = app / exe
    else:
        target = Path(args[0])
    print(normalize(target))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())