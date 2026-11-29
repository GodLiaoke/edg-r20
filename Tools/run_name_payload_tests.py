#!/usr/bin/env python3
from pathlib import Path
import argparse
import subprocess
import tempfile
root=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('--baseline',type=Path);args=p.parse_args()
with tempfile.TemporaryDirectory(prefix='sakura-name-payload-') as directory:
    exe=Path(directory)/'test'
    subprocess.run(['clang++','-std=c++17','-Wall','-Wextra','-Werror','-fsanitize=address,undefined','-g',
        *(['-DBASELINE'] if args.baseline else []),'-I',str((args.baseline or root)/'Application/ESPOverlay/ESP'),
        str(root/'Tests/NamePayloadCases.cpp'),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
