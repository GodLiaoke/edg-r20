#!/usr/bin/env python3
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="sakura-sandbox-policy-") as tmp:
    executable = Path(tmp) / "sandbox-policy"
    subprocess.run([
        "clang++", "-std=c++17", "-Wall", "-Wextra", "-Werror",
        "-fsanitize=address,undefined", "-g",
        "-I", str(root / "BaseBin/libroothider/src"),
        str(root / "Tests/ForcedSandboxPolicyCases.cpp"),
        "-o", str(executable),
    ], check=True)
    subprocess.run([str(executable)], check=True)
