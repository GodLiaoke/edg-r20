#!/usr/bin/env python3
"""Exercise production entity readers, or reproduce R1 defects from its source."""
import argparse
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser()
p.add_argument('--baseline', type=Path)
args = p.parse_args()
with tempfile.TemporaryDirectory(prefix='sakura-entity-') as directory:
    tmp = Path(directory)
    include = (args.baseline or root) / 'Application/ESPOverlay/ESP'
    flags = []
    if args.baseline:
        source = (include / 'DrawESP.mm').read_text()
        for name, start, end in [
            ('name', 'static std::string ResolveBoneName(', 'static inline std::string LowerCopy'),
            ('chain', 'static inline bool ClassChainMatches(', 'static inline bool ObjectClassChainMatches('),
        ]:
            begin = source.index(start)
            (tmp / f'baseline-{name}.inc').write_text(source[begin:source.index(end, begin)])
        flags = ['-DENTITY_BASELINE']
    exe = tmp / 'entities'
    subprocess.run(['clang++', '-std=c++17', '-Wall', '-Wextra', '-Werror',
                    '-fsanitize=address,undefined', '-g', *flags, '-I', str(include), '-I', str(tmp),
                    str(root / 'Tests/EntityRuntimeTests.cpp'), '-o', str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
