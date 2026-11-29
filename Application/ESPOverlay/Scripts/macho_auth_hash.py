#!/usr/bin/env python3
"""Hash stable, file-backed ``__TEXT`` sections of a thin arm64 Mach-O.

TrollStore/CoreTrust installation can replace the code-signature blob and may
rewrite Mach-O header/load-command metadata.  Those bytes are deliberately not
part of this digest.  Executable code and read-only constants live in
file-backed ``__TEXT`` sections and remain byte-for-byte stable across signing
and installation.

The byte stream below is also implemented by
``SDAuthClient.mm::NormalizedMachOExecutableSHA256``:

    DOMAIN || (segname[16] || sectname[16] || size_le64 || contents)*
           || section_count_le32
"""

from __future__ import annotations

import hashlib
import struct
import sys
from pathlib import Path


MH_MAGIC_64 = 0xFEEDFACF
LC_SEGMENT_64 = 0x19
MACH_HEADER_64_SIZE = 32
SEGMENT_COMMAND_64_SIZE = 72
SECTION_64_SIZE = 80
SECTION_TYPE_MASK = 0xFF
S_ZEROFILL = 0x01
S_GB_ZEROFILL = 0x0C
S_THREAD_LOCAL_ZEROFILL = 0x12
ZERO_FILL_SECTION_TYPES = {
    S_ZEROFILL,
    S_GB_ZEROFILL,
    S_THREAD_LOCAL_ZEROFILL,
}
TEXT_SEGMENT_NAME = b"__TEXT".ljust(16, b"\0")
TEXT_SECTION_NAME = b"__text".ljust(16, b"\0")
HASH_DOMAIN = b"SDAUTH-MACHO-TEXT-SECTIONS-V1\0"


def normalized_sha256(path: Path) -> str:
    data = path.read_bytes()
    if len(data) < MACH_HEADER_64_SIZE:
        raise ValueError("file is shorter than mach_header_64")
    (magic,) = struct.unpack_from("<I", data, 0)
    ncmds, sizeofcmds = struct.unpack_from("<II", data, 16)
    if magic != MH_MAGIC_64 or not (0 < ncmds <= 4096):
        raise ValueError("expected a thin little-endian Mach-O 64 executable")
    if MACH_HEADER_64_SIZE + sizeofcmds > len(data):
        raise ValueError("load-command table exceeds file")

    selected: list[tuple[bytes, bytes, int, int]] = []
    text_segment_count = 0
    has_primary_text = False
    cursor = MACH_HEADER_64_SIZE
    for _ in range(ncmds):
        if cursor + 8 > len(data):
            raise ValueError("truncated load command")
        command, command_size = struct.unpack_from("<II", data, cursor)
        if command_size < 8 or cursor + command_size > len(data):
            raise ValueError("invalid load command size")
        if command == LC_SEGMENT_64:
            if command_size < SEGMENT_COMMAND_64_SIZE:
                raise ValueError("truncated segment_command_64")
            segment_name = data[cursor + 8 : cursor + 24]
            file_offset, file_size = struct.unpack_from("<QQ", data, cursor + 40)
            (section_count,) = struct.unpack_from("<I", data, cursor + 64)
            section_table_size = section_count * SECTION_64_SIZE
            if SEGMENT_COMMAND_64_SIZE + section_table_size > command_size:
                raise ValueError("section table exceeds segment command")

            if segment_name == TEXT_SEGMENT_NAME:
                text_segment_count += 1
                if file_offset > len(data) or file_size > len(data) - file_offset:
                    raise ValueError("__TEXT segment exceeds file")
                segment_end = file_offset + file_size
                section_cursor = cursor + SEGMENT_COMMAND_64_SIZE
                for _section_index in range(section_count):
                    section_end = section_cursor + SECTION_64_SIZE
                    if section_end > cursor + command_size:
                        raise ValueError("truncated section_64")
                    section_name = data[section_cursor : section_cursor + 16]
                    declared_segment = data[section_cursor + 16 : section_cursor + 32]
                    (section_size,) = struct.unpack_from("<Q", data, section_cursor + 40)
                    section_offset, section_flags = struct.unpack_from(
                        "<I12xI", data, section_cursor + 48
                    )
                    section_cursor = section_end

                    if declared_segment != TEXT_SEGMENT_NAME:
                        raise ValueError("__TEXT section has mismatched segname")
                    if section_size == 0:
                        continue
                    if (section_flags & SECTION_TYPE_MASK) in ZERO_FILL_SECTION_TYPES:
                        continue
                    if section_offset > len(data) or section_size > len(data) - section_offset:
                        raise ValueError("__TEXT section exceeds file")
                    if section_offset < file_offset or section_offset + section_size > segment_end:
                        raise ValueError("__TEXT section exceeds segment file range")
                    selected.append(
                        (segment_name, section_name, section_size, section_offset)
                    )
                    if section_name == TEXT_SECTION_NAME:
                        has_primary_text = True
        cursor += command_size

    if cursor != MACH_HEADER_64_SIZE + sizeofcmds:
        raise ValueError("load-command table size mismatch")
    if text_segment_count != 1 or not has_primary_text or not selected:
        raise ValueError("expected one __TEXT segment containing __text")

    digest = hashlib.sha256()
    digest.update(HASH_DOMAIN)
    for segment_name, section_name, section_size, section_offset in selected:
        digest.update(segment_name)
        digest.update(section_name)
        digest.update(struct.pack("<Q", section_size))
        digest.update(data[section_offset : section_offset + section_size])
    digest.update(struct.pack("<I", len(selected)))
    return digest.hexdigest()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(f"usage: {Path(sys.argv[0]).name} MACH_O")
    print(normalized_sha256(Path(sys.argv[1])))
