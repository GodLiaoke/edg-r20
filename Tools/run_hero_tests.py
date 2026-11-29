#!/usr/bin/env python3
"""Run the same failed-read and hero fallback cases against either source tree."""
from pathlib import Path
import argparse, subprocess, tempfile
root = Path(__file__).resolve().parents[1]
p = argparse.ArgumentParser()
p.add_argument('--source', type=Path, default=root)
args = p.parse_args()
header=(args.source/'Application/ESPOverlay/ESP/DeltaForceDetails.h').read_text()
flags=['-DHERO_BASELINE'] if 'CurrentHeroID' not in header else []
with tempfile.TemporaryDirectory(prefix='sakura-hero-') as tmp:
    exe = Path(tmp) / 'hero-tests'
    subprocess.run(['clang++', '-std=c++17', '-fsanitize=address,undefined', '-g', *flags,
                    '-I', str(args.source / 'Application/ESPOverlay/ESP'),
                    str(root / 'Tests/HeroFallbackCases.cpp'), '-o', str(exe)], check=True)
    raise SystemExit(subprocess.run([str(exe)]).returncode)
