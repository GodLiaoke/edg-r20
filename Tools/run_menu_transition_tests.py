#!/usr/bin/env python3
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]
esp=root/'Application/ESPOverlay/ESP'
with tempfile.TemporaryDirectory(prefix='sakura-menu-transition-') as temporary:
    executable=Path(temporary)/'menu-transition'
    subprocess.run(['clang++','-std=c++17','-fsanitize=address,undefined','-g',
        '-I',str(esp),'-I',str(esp/'ImGui'),str(root/'Tests/MenuTransitionCases.cpp'),
        *[str(esp/'ImGui'/name) for name in ['imgui.cpp','imgui_draw.cpp','imgui_tables.cpp','imgui_widgets.cpp']],
        '-o',str(executable)],check=True)
    raise SystemExit(subprocess.run([str(executable)]).returncode)
