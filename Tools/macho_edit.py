#!/usr/bin/env python3
"""Pure-python Mach-O load-command reader/rewriter (install_name_tool/otool stand-in).

Used by the Linux cross build: the ubuntu runners have no `install_name_tool`
and no `otool`, and the transport step needs both to rename the dylib /
framework dependency paths inside every Mach-O in the app bundle.

Supported:
  * thin 64-bit little-endian Mach-O (what we link on Linux)
  * universal (fat) binaries: every slice is patched, offsets preserved
  * LC_ID_DYLIB / LC_LOAD_DYLIB / LC_LOAD_WEAK_DYLIB / LC_REEXPORT_DYLIB /
    LC_LOAD_UPWARD_DYLIB / LC_LAZY_LOAD_DYLIB
  * growing a path in place when the linker left header padding
    (`-headerpad`), shrinking it otherwise

Public API:
    is_macho(path) -> bool
    slices(path) -> list[Slice]
    dylib_paths(path) -> list[(kind, path)]
    change(path, old, new) -> int            # like install_name_tool -change
    set_id(path, new) -> int                 # like install_name_tool -id
CLI:
    python3 Tools/macho_edit.py -L FILE
    python3 Tools/macho_edit.py -change OLD NEW FILE
    python3 Tools/macho_edit.py -id NEW FILE
"""
from __future__ import annotations

import struct
import sys
from dataclasses import dataclass, field
from pathlib import Path

MH_MAGIC = 0xFEEDFACE
MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
FAT_MAGIC_64 = 0xCAFEBABF

LC_SEGMENT = 0x1
LC_SEGMENT_64 = 0x19
LC_ID_DYLIB = 0xD
LC_LOAD_DYLIB = 0xC
LC_LOAD_WEAK_DYLIB = 0x80000018
LC_REEXPORT_DYLIB = 0x8000001F
LC_LOAD_UPWARD_DYLIB = 0x80000023
LC_LAZY_LOAD_DYLIB = 0x20

DYLIB_COMMANDS = {
    LC_ID_DYLIB,
    LC_LOAD_DYLIB,
    LC_LOAD_WEAK_DYLIB,
    LC_REEXPORT_DYLIB,
    LC_LOAD_UPWARD_DYLIB,
    LC_LAZY_LOAD_DYLIB,
}
COMMAND_NAMES = {
    LC_ID_DYLIB: 'LC_ID_DYLIB',
    LC_LOAD_DYLIB: 'LC_LOAD_DYLIB',
    LC_LOAD_WEAK_DYLIB: 'LC_LOAD_WEAK_DYLIB',
    LC_REEXPORT_DYLIB: 'LC_REEXPORT_DYLIB',
    LC_LOAD_UPWARD_DYLIB: 'LC_LOAD_UPWARD_DYLIB',
    LC_LAZY_LOAD_DYLIB: 'LC_LAZY_LOAD_DYLIB',
}

HEADER_64 = struct.Struct('<IiiIIIII')      # magic cputype cpusubtype filetype ncmds sizeofcmds flags reserved
HEADER_32 = struct.Struct('<IiiIIII')
SEGMENT_64 = struct.Struct('<II16sQQQQiiII')
SECTION_64 = struct.Struct('<16s16sQQIIIIIIII')
SEGMENT_32 = struct.Struct('<II16sIIIIiiII')
SECTION_32 = struct.Struct('<16s16sIIIIIIIII')
DYLIB = struct.Struct('<IIIIII')             # cmd cmdsize name_offset timestamp cur_ver compat_ver
ZEROFILL_TYPES = {0x1, 0xC, 0x12}


class MachOError(SystemExit):
    pass


def _u32(data: bytes, offset: int) -> int:
    return struct.unpack_from('<I', data, offset)[0]


def _name(raw: bytes) -> bytes:
    return raw.split(b'\0', 1)[0]


def _macho_kind(data: bytes) -> str | None:
    if len(data) < 8:
        return None
    magic_le = struct.unpack_from('<I', data, 0)[0]
    magic_be = struct.unpack_from('>I', data, 0)[0]
    if magic_le in (MH_MAGIC, MH_MAGIC_64):
        return 'thin64' if magic_le == MH_MAGIC_64 else 'thin32'
    if magic_be in (MH_MAGIC, MH_MAGIC_64):
        # byte-swapped thin binary: not something we produce
        return None
    if magic_be in (FAT_MAGIC, FAT_MAGIC_64):
        return 'fat64' if magic_be == FAT_MAGIC_64 else 'fat32'
    return None


def is_macho(path: Path) -> bool:
    path = Path(path)
    if not path.is_file() or path.is_symlink():
        return False
    with path.open('rb') as handle:
        return _macho_kind(handle.read(8)) is not None


@dataclass
class Slice:
    """One thin Mach-O inside a (possibly fat) file."""
    offset: int                     # absolute offset of the mach_header inside the file
    size: int                       # bytes of this slice in the file
    header: tuple = field(default_factory=tuple)
    commands: list = field(default_factory=list)   # [(file_offset, cmd, cmdsize, raw)]

    @property
    def is64(self) -> bool:
        return self.header[0] == MH_MAGIC_64

    @property
    def first_section_offset(self) -> int:
        """Lowest file offset of payload data, i.e. the end of the header slack."""
        lowest = None
        for offset, cmd, cmdsize, raw in self.commands:
            if cmd == LC_SEGMENT_64:
                (_, _, segname, vmaddr, vmsize, fileoff, filesize,
                 maxprot, initprot, nsects, flags) = SEGMENT_64.unpack_from(raw, 0)
                base = SEGMENT_64.size
                sect = SECTION_64
            elif cmd == LC_SEGMENT:
                (_, _, segname, vmaddr, vmsize, fileoff, filesize,
                 maxprot, initprot, nsects, flags) = SEGMENT_32.unpack_from(raw, 0)
                base = SEGMENT_32.size
                sect = SECTION_32
            else:
                continue
            for index in range(nsects):
                fields = sect.unpack_from(raw, base + index * sect.size)
                if cmd == LC_SEGMENT_64:
                    s_offset, s_size, s_flags = fields[4], fields[3], fields[8]
                else:
                    s_offset, s_size, s_flags = fields[4], fields[3], fields[8]
                if s_size == 0 or (s_flags & 0xFF) in ZEROFILL_TYPES:
                    continue
                if s_offset <= 0:
                    continue
                lowest = s_offset if lowest is None else min(lowest, s_offset)
        return lowest if lowest is not None else 0

    def dylibs(self):
        for offset, cmd, cmdsize, raw in self.commands:
            if cmd not in DYLIB_COMMANDS or cmdsize < DYLIB.size:
                continue
            name_offset = struct.unpack_from('<I', raw, 8)[0]
            if not 0 < name_offset < cmdsize:
                continue
            text = raw[name_offset:cmdsize].split(b'\0', 1)[0]
            yield cmd, text.decode('utf-8', 'replace')


def _parse_slice(data: bytes, base: int, size: int) -> Slice:
    if size < HEADER_64.size:
        raise MachOError('slice too small')
    magic = struct.unpack_from('<I', data, base)[0]
    if magic == MH_MAGIC_64:
        header = HEADER_64.unpack_from(data, base)
    elif magic == MH_MAGIC:
        header = HEADER_32.unpack_from(data, base)
    else:
        raise MachOError(f'unexpected machine magic {magic:#x} at {base}')
    ncmds, sizeofcmds = header[4], header[5]
    header_size = HEADER_64.size if magic == MH_MAGIC_64 else HEADER_32.size
    if ncmds > 8192 or header_size + sizeofcmds > size:
        raise MachOError('corrupt load command table')
    commands = []
    offset = base + header_size
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from('<II', data, offset)
        if cmdsize < 8 or offset + cmdsize > base + size:
            raise MachOError(f'corrupt load command at {offset}')
        commands.append((offset, cmd, cmdsize, data[offset:offset + cmdsize]))
        offset += cmdsize
    if offset != base + header_size + sizeofcmds:
        raise MachOError('load command walk did not consume sizeofcmds')
    return Slice(offset=base, size=size, header=header, commands=commands)


def slices(path: Path) -> list[Slice]:
    path = Path(path)
    data = path.read_bytes()
    kind = _macho_kind(data)
    if kind is None:
        raise MachOError(f'not a Mach-O file: {path}')
    if kind == 'fat64':
        nfat = struct.unpack_from('>I', data, 4)[0]
        result = []
        for index in range(nfat):
            base = 8 + index * 32
            _, _, offset, size, _, _ = struct.unpack_from('>iiIIII', data, base)
            result.append(_parse_slice(data, offset, size))
        return result
    if kind == 'fat32':
        nfat = struct.unpack_from('>I', data, 4)[0]
        result = []
        for index in range(nfat):
            base = 8 + index * 20
            _, _, offset, size, _ = struct.unpack_from('>iiIII', data, base)
            result.append(_parse_slice(data, offset, size))
        return result
    return [_parse_slice(data, 0, len(data))]


def dylib_paths(path: Path) -> list[tuple[str, str]]:
    result = []
    for sl in slices(path):
        for cmd, value in sl.dylibs():
            result.append((COMMAND_NAMES.get(cmd, hex(cmd)), value))
    return result


def _padded(text: bytes, align: int) -> bytes:
    """Align a dylib command body (header 24 bytes + name) to `align`."""
    raw_len = DYLIB.size + len(text) + 1
    return text, raw_len + (-raw_len % align)


def _rewrite(path: Path, mutate) -> int:
    """Apply `mutate(kind, text) -> new_text|None` to every dylib command.

    `kind` is the command constant; returning None leaves the entry alone.
    Returns the number of rewritten paths.
    """
    path = Path(path)
    data = bytearray(path.read_bytes())
    total_changes = 0
    for sl in slices(path):
        align = 8 if sl.is64 else 4
        header_size = HEADER_64.size if sl.is64 else HEADER_32.size
        changed_any = False
        new_commands = []
        for offset, cmd, cmdsize, raw in sl.commands:
            if cmd in DYLIB_COMMANDS and cmdsize >= DYLIB.size:
                name_offset = struct.unpack_from('<I', raw, 8)[0]
                old = raw[name_offset:cmdsize].split(b'\0', 1)[0]
                new = mutate(cmd, old.decode('utf-8', 'replace'))
                if new is not None and new.encode() != old:
                    if b'\0' in new.encode():
                        raise MachOError('dylib path may not contain NUL')
                    body = DYLIB.pack(cmd, 0, DYLIB.size, 0, 0, 0) + new.encode() + b'\0'
                    padded = len(body) + (-len(body) % align)
                    raw = body + b'\0' * (padded - len(body))
                    struct.pack_into('<II', raw_buf := bytearray(raw), 0, cmd, padded)
                    raw = bytes(raw_buf)
                    cmdsize = padded
                    changed_any = True
                    total_changes += 1
            new_commands.append((cmd, cmdsize, raw))

        if not changed_any:
            continue
        blob = b''.join(raw for _, _, raw in new_commands)
        if len(blob) % align:
            blob += b'\0' * (align - len(blob) % align)
        old_end = sl.offset + header_size + sl.header[5]
        new_end = sl.offset + header_size + len(blob)
        if new_end > old_end:
            limit = sl.offset + sl.first_section_offset
            if limit and new_end > limit:
                raise MachOError(
                    f'{path}: no header padding for load command growth '
                    f'(need {new_end - old_end} more bytes; link with -headerpad)')
        header = bytearray(HEADER_64.pack(*sl.header) if sl.is64 else HEADER_32.pack(*sl.header))
        # magic+cputype+cpusubtype+filetype == 16 bytes for both header flavours
        struct.pack_into('<I', header, 16, len(new_commands))
        struct.pack_into('<I', header, 20, len(blob))
        data[sl.offset:sl.offset + header_size] = header
        data[sl.offset + header_size:sl.offset + header_size + len(blob)] = blob
        if new_end < old_end:
            data[new_end:old_end] = b'\0' * (old_end - new_end)
    path.write_bytes(bytes(data))
    return total_changes


def change(path: Path, old: str, new: str) -> int:
    """install_name_tool -change OLD NEW FILE"""
    def mutate(kind, text):
        if kind == LC_ID_DYLIB:
            return None
        return new if text == old else None

    return _rewrite(path, mutate)


def set_id(path: Path, new: str) -> int:
    """install_name_tool -id NEW FILE"""
    def mutate(kind, text):
        return new if kind == LC_ID_DYLIB else None

    return _rewrite(path, mutate)


def main(argv: list[str]) -> int:
    if not argv:
        print(__doc__)
        return 2
    args = list(argv)
    if args[0] == '-L':
        for kind, value in dylib_paths(Path(args[1])):
            print(f'\t{value} ({kind})')
        return 0
    if args[0] == '-change':
        print(change(Path(args[3]), args[1], args[2]))
        return 0
    if args[0] == '-id':
        print(set_id(Path(args[2]), args[1]))
        return 0
    print(__doc__)
    return 2


if __name__ == '__main__':
    raise SystemExit(main(sys.argv[1:]))