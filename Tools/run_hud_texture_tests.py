#!/usr/bin/env python3
from pathlib import Path
import argparse
import resource
import signal
import subprocess
import tempfile

root=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser()
p.add_argument('--baseline',type=Path)
p.add_argument('--thread-sanitizer',action='store_true')
p.add_argument('--metal',action='store_true')
args=p.parse_args()
target=(args.baseline or root).resolve()
esp=target/'Application/ESPOverlay/ESP'
with tempfile.TemporaryDirectory(prefix='sakura-textures-') as directory:
    binary=Path(directory)/'test'
    subprocess.run(['clang++','-std=c++17','-g',
        *(['-x','objective-c++','-fobjc-arc','-DHUD_METAL_TEST'] if args.metal else []),
        '-fsanitize='+('thread' if args.thread_sanitizer else 'address,undefined'),
        *(['-DBASELINE'] if args.baseline else []),
        '-I',str(esp),'-I',str(esp/'HUD'),'-I',str(esp/'ImGui'),
        str(root/'Tests/HUDTextureCases.cpp'),
        *[str(esp/'ImGui'/name) for name in ['imgui.cpp','imgui_draw.cpp','imgui_tables.cpp','imgui_widgets.cpp']],
        *([str(esp/'ImGui/imgui_impl_metal.mm'),'-framework','Metal','-framework','MetalKit','-framework','Foundation','-framework','QuartzCore'] if args.metal else []),
        '-pthread','-o',str(binary)],check=True)
    def no_core():resource.setrlimit(resource.RLIMIT_CORE,(0,0))
    modes=['stress'] if args.thread_sanitizer else ['late-growth','retirement']+([] if args.baseline else ['stress'])
    for mode in modes:
        if args.baseline:
            result=subprocess.run([str(binary),mode],text=True,capture_output=True,preexec_fn=no_core)
            print(result.stdout,end=''); print(result.stderr,end='')
            assert result.returncode==-signal.SIGABRT,(mode,result.returncode)
            assert "wasn't uploaded to graphics system" in result.stderr
            print(f'BASELINE REPRODUCED: {mode}; GetTexID texture assertion; SIGABRT (-6)')
        else:
            subprocess.run([str(binary),mode],check=True)
