#!/usr/bin/env python3
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
subprocess.run([
    sys.executable,
    str(root / "Tests/SecurityScanCases.py"),
    str(root),
], check=True)
