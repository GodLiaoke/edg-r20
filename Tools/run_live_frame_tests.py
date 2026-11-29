#!/usr/bin/env python3
from pathlib import Path
import subprocess, tempfile
root=Path(__file__).resolve().parents[1]
esp=root/'Application/ESPOverlay/ESP'
with tempfile.TemporaryDirectory(prefix='sakura-live-') as tmp:
    exe=Path(tmp)/'live'
    subprocess.run(['clang++','-std=c++17','-g','-fsanitize=address,undefined',
        '-I',str(esp/'HUD'),'-I',str(esp/'ImGui'),str(root/'Tests/LiveFrameCases.cpp'),
        *[str(esp/'ImGui'/n) for n in ['imgui.cpp','imgui_draw.cpp','imgui_tables.cpp','imgui_widgets.cpp']],
        '-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
