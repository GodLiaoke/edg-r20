#!/usr/bin/env python3
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]
cases=[('frame-rate','HUDFrameRateCases.cpp'),('scene','SceneRuntimeCases.cpp'),
       ('latest-discovery','LatestDiscoveryCases.cpp')]
with tempfile.TemporaryDirectory(prefix='sakura-performance-') as directory:
    for name,source in cases:
        executable=Path(directory)/name
        subprocess.run(['clang++','-std=c++17','-Wall','-Wextra','-Werror',
            '-fsanitize=address,undefined','-g','-I',str(root/'Application/ESPOverlay/ESP'),
            str(root/'Tests'/source),'-o',str(executable)],check=True)
        subprocess.run([str(executable)],check=True)
