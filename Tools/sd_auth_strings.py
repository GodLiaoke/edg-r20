#!/usr/bin/env python3
"""Decode / re-encode the SDAuthProtectedCore string table.

The table in Protection/SDAuthProtectedCore.c is a stream cipher keyed per
entry (seed) with an FNV-1a tag guard.  Re-encoding keeps the same seed and
recomputes ciphertext + tag, so the self-test still passes.

Usage:
  python3 Tools/sd_auth_strings.py dump            # print every entry
  python3 Tools/sd_auth_strings.py set ID VALUE    # rewrite one entry
  python3 Tools/sd_auth_strings.py setmany k=v ... # rewrite several
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'Application/ESPOverlay/Protection/SDAuthProtectedCore.c'
HEADER = ROOT / 'Application/ESPOverlay/Protection/SDAuthProtectedCore.h'

MASK32 = 0xFFFFFFFF


def rotl(v: int, c: int) -> int:
    c &= 31
    return ((v << c) | (v >> ((32 - c) & 31))) & MASK32


def next_state(state: int, index: int) -> int:
    state ^= (state << 13) & MASK32
    state ^= state >> 17
    state ^= (state << 5) & MASK32
    state = (state + 0x9E3779B9 + (index + 1) * 0x7F4A7C15) & MASK32
    return rotl(state, (index % 13) + 5)


def mask_byte(state: int) -> int:
    return ((state >> 24) ^ (state >> 15) ^ (state >> 7) ^ state) & 0xFF


def tag_of(data: bytes) -> int:
    value = 0x811C9DC5
    for b in data:
        value ^= b
        value = (value * 0x01000193) & MASK32
    return value


def decode(cipher: bytes, seed: int) -> bytes:
    state = seed ^ 0xA5C31E27
    out = bytearray()
    for i, b in enumerate(cipher):
        state = next_state(state, i)
        out.append(b ^ mask_byte(state))
    return bytes(out)


def encode(plain: bytes, seed: int) -> bytes:
    state = seed ^ 0xA5C31E27
    out = bytearray()
    for i, b in enumerate(plain):
        state = next_state(state, i)
        out.append(b ^ mask_byte(state))
    return bytes(out)


def enum_names() -> dict[int, str]:
    text = HEADER.read_text(encoding='utf-8')
    names = {}
    for m in re.finditer(r'SDAuthProtectedString(\w+)\s*=\s*(\d+)', text):
        names[int(m.group(2))] = m.group(1)
    return names


class Table:
    def __init__(self, text: str):
        self.text = text

    def parse(self):
        arrays = {}
        for m in re.finditer(r'static const uint8_t (kS\d+)\[\] = \{([^}]*)\};', self.text):
            arrays[m.group(1)] = [int(x, 16) for x in re.findall(r'0x([0-9a-fA-F]{2})', m.group(2))]
        entries = []
        for m in re.finditer(r'\{kS(\d+), (\d+), 0x([0-9a-fA-F]+)u, 0x([0-9a-fA-F]+)u\}', self.text):
            entries.append({
                'array': 'kS' + m.group(1),
                'length': int(m.group(2)),
                'seed': int(m.group(3), 16),
                'tag': int(m.group(4), 16),
                'span': m.span(),
            })
        return arrays, entries

    def rewrite(self, index: int, value: str) -> None:
        arrays, entries = self.parse()
        entry = entries[index]
        seed = entry['seed']
        plain = value.encode('utf-8')
        cipher = encode(plain, seed)
        new_tag = tag_of(plain)
        array_name = entry['array']
        # replace the C array literal with the new ciphertext (same array name)
        pattern = re.compile(r'static const uint8_t ' + array_name + r'\[\] = \{[^}]*\};')
        literal = ', '.join('0x%02x' % b for b in cipher)
        self.text = pattern.sub('static const uint8_t %s[] = {%s};' % (array_name, literal), self.text, count=1)
        # update the entries row (index is positional, but rewrite by span is fragile
        # after the array edit) -> rebuild by scanning again
        arrays, entries = self.parse()
        entry = entries[index]
        row = '{' + '%s, %d, 0x%08xu, 0x%08xu' % (array_name, len(plain), seed, new_tag) + '}'
        span_pattern = re.compile(r'\{' + array_name + r', \d+, 0x[0-9a-fA-F]+u, 0x[0-9a-fA-F]+u\}')
        self.text = span_pattern.sub(row, self.text, count=1)


def main():
    table = Table(SOURCE.read_text(encoding='utf-8'))
    arrays, entries = table.parse()
    names = enum_names()
    argv = sys.argv[1:]
    if not argv or argv[0] == 'dump':
        print('entries:', len(entries))
        for i, e in enumerate(entries):
            cipher = bytes(arrays[e['array']])
            plain = decode(cipher[:e['length']], e['seed'])
            ok = tag_of(plain) == e['tag']
            label = names.get(i, '?')
            printable = plain.decode('utf-8', 'replace')
            print('%2d %-42s %s %r' % (i, label, 'OK ' if ok else 'BAD', printable))
        return 0

    if argv[0] == 'set' and len(argv) == 3:
        pairs = [(int(argv[1]), argv[2])]
    elif argv[0] == 'setmany':
        pairs = []
        for item in argv[1:]:
            key, _, value = item.partition('=')
            pairs.append((int(key), value))
    else:
        print(__doc__)
        return 2

    for index, value in pairs:
        old = decode(bytes(arrays[entries[index]['array']])[:entries[index]['length']],
                     entries[index]['seed']).decode('utf-8', 'replace')
        table.rewrite(index, value)
        arrays, entries = table.parse()
        print('set %d (%s): %r -> %r' % (index, names.get(index, '?'), old, value))

    SOURCE.write_text(table.text, encoding='utf-8')
    # self-check
    arrays, entries = table.parse()
    broken = [i for i, e in enumerate(entries)
              if tag_of(decode(bytes(arrays[e['array']])[:e['length']], e['seed'])) != e['tag']]
    print('SELF-TEST:', 'PASS' if not broken else 'FAIL %s' % broken)
    return 0 if not broken else 1


if __name__ == '__main__':
    raise SystemExit(main())