#!/usr/bin/env python3
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
esp = root / "Application/ESPOverlay/ESP"
with tempfile.TemporaryDirectory(prefix="sakura-native-aim-") as tmp:
    executable = Path(tmp) / "native-aim"
    subprocess.run([
        "clang++", "-std=c++20", "-Wall", "-Wextra", "-Werror",
        "-fsanitize=address,undefined", "-g",
        "-I", str(esp),
        str(root / "Tests/NativeAimCases.cpp"),
        str(esp / "NativeAimAssist.cpp"),
        "-o", str(executable),
    ], check=True)
    subprocess.run([str(executable)], check=True)
