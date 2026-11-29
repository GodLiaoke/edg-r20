#!/usr/bin/env python3
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source_root = root

source = (source_root / "Application/ESPOverlay/ESP/DrawESP.mm").read_text()
start = source.index("static const char *JuesheWeaponNameFromCode(")
end = source.index("static std::string JuesheReadHeldWeaponName(", start)

with tempfile.TemporaryDirectory(prefix="sakura-weapon-name-") as tmp:
    directory = Path(tmp)
    (directory / "actual-weapon.inc").write_text(source[start:end])
    (directory / "DeltaForceWeaponTable.h").write_text(
        (source_root / "Application/ESPOverlay/ESP/DeltaForceWeaponTable.h").read_text()
    )
    executable = directory / "weapon-name"
    subprocess.run([
        "clang++", "-std=c++17", "-Wall", "-Wextra", "-Werror",
        "-fsanitize=address,undefined", "-g", "-I", str(directory),
        str(root / "Tests/WeaponNameCases.cpp"), "-o", str(executable),
    ], check=True)
    subprocess.run([str(executable)], check=True)
