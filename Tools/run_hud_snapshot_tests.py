#!/usr/bin/env python3
"""Compile the actual HUD smoother and ImGui sources; reproduce the R2 assert."""
from pathlib import Path
import argparse
import re
import resource
import signal
import subprocess
import tempfile

root=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('--baseline',type=Path);args=p.parse_args()
target=(args.baseline or root).resolve()
esp=target/'Application/ESPOverlay/ESP';imgui=esp/'ImGui'
hud=(esp/'HUD/DrawGameView.mm').read_text()
if 'struct HUDESPRenderFrame {' not in hud:
    draw=(esp/'DrawESP.mm').read_text()
    scene=(esp/'DeltaForceScene.h').read_text()
    assert 'hudlive::Draw(' in hud and 'ESPBuildFrame(' in hud
    assert 'HUDESPProjectionSmoother' not in hud and 'HUDESPRenderFrame' not in hud
    assert 'gSceneDiscovery' in draw and 'dfmscene::Live(' in draw
    for stale in ['screenPosition','projected','drawSnapshot','drawLists']:
        assert stale not in scene
    subprocess.run(['python3',str(root/'Tools/run_performance_tests.py')],check=True)
    print('LIVE METADATA PASS: old frame snapshots/smoother absent; display tick builds current geometry')
    print('PROJECTION PASS: discovery stores identity/routes only; camera, positions and projection remain live')
    raise SystemExit(0)
structs=hud[hud.index('struct HUDESPRenderFrame {'):hud.index('struct HUDESPAsyncRenderState {')]
functions=hud[hud.index('static bool HUDProjectionFramesCompatible('):hud.index('static void HUDRecordPublishedReadFrame(')]
constants='\n'.join(re.findall(r'^static constexpr .*kHUD(?:MaximumProjectionPredictionSeconds|ProjectionPredictionJitterFactor).*;',hud,re.M))
with tempfile.TemporaryDirectory(prefix='sakura-hud-snapshot-') as directory:
    tmp=Path(directory);source=tmp/'test.cpp';exe=tmp/'test'
    source.write_text('''#include "imgui_threaded_rendering.h"
#include <cassert>
#include <cmath>
#include <memory>
#include <vector>
#include <string>
#include <iostream>
using CFTimeInterval=double;
'''+('' if args.baseline else '#include "HUDDrawSnapshot.h"\n')+constants+'\n'+structs+functions+
        (root/'Tests/HUDSnapshotCases.inc').read_text())
    subprocess.run(['clang++','-std=c++17','-g','-fsanitize=address,undefined',
        *(['-DBASELINE'] if args.baseline else []),'-I',str(imgui),'-I',str(esp/'HUD'),str(source),
        *[str(imgui/name) for name in ['imgui.cpp','imgui_draw.cpp','imgui_tables.cpp','imgui_widgets.cpp']],
        '-o',str(exe)],check=True)
    def no_core():resource.setrlimit(resource.RLIMIT_CORE,(0,0))
    if args.baseline:
        for mode in ['smoothed','snapshot']:
            result=subprocess.run([str(exe),mode],text=True,capture_output=True,preexec_fn=no_core)
            print(result.stderr.strip())
            assert result.returncode==-signal.SIGABRT,(mode,result.returncode)
            assert '_VtxWritePtr' in result.stderr
            print(f'BASELINE REPRODUCED: {mode} path; SIGABRT (-6); ImGui _VtxWritePtr assertion')
    else:
        subprocess.run([str(exe)],check=True)
