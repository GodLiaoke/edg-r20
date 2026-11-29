#!/usr/bin/env python3
"""Compile the production reader against bounded host-memory fixtures."""
from pathlib import Path
import subprocess, tempfile
root=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='sakura-uedump-') as directory:
    exe=Path(directory)/'reader'
    subprocess.run(['clang++','-std=c++17','-Wall','-Wextra','-Werror','-fsanitize=address,undefined','-g',
        '-I',str(root/'Application/ESPOverlay/ESP'),str(root/'Tests/UEDumpRuntimeTests.cpp'),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
