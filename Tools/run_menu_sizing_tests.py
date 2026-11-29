#!/usr/bin/env python3
from pathlib import Path
import argparse,subprocess,tempfile
root=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('--source',type=Path,default=root);args=p.parse_args()
esp=args.source/'Application/ESPOverlay/ESP'
with tempfile.TemporaryDirectory(prefix='sakura-menu-sizing-') as tmp:
 exe=Path(tmp)/'sizing'
 subprocess.run(['clang++','-std=c++17','-I',str(esp/'HanaBi'),'-I',str(esp/'ImGui'),
  str(root/'Tests/MenuSizingCases.cpp'),'-o',str(exe)],check=True)
 raise SystemExit(subprocess.run([str(exe)]).returncode)
