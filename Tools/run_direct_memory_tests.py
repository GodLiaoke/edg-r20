#!/usr/bin/env python3
"""Exercise production C transfers and backend state functions with host doubles.

Only platform/kernel dependencies are substituted. The compiler receives the
original function bodies selected from the specified source tree. This checks
contracts and synchronization, not iOS kernel layouts or live device latency.
"""
from pathlib import Path
import argparse
import subprocess
import tempfile

repo=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('--root',type=Path,default=repo)
p.add_argument('--baseline',action='store_true');p.add_argument('--tsan',action='store_true');args=p.parse_args()
source=args.root.resolve();tests=repo/'Tests'

def run(cmd):
    subprocess.run([str(x) for x in cmd],check=True)

with tempfile.TemporaryDirectory(prefix='sakura-memory-test-') as directory:
    tmp=Path(directory)
    code=(source/'BaseBin/libjailbreak/src/primitives.c').read_text()
    pages=code[code.index('void enumerate_pages('):code.index('int _kreadbuf_phys(')]
    transfers=code[code.index('int vreadbuf('):code.index('// Convenience Wrappers')]
    c=tmp/'primitives.c'
    c.write_text((tests/'DirectMemoryPrimitiveFixture.c').read_text().replace('// @PRODUCTION@',pages+transfers))
    sanitizer='-fsanitize=thread' if args.tsan else '-fsanitize=address,undefined'
    run(['clang','-std=gnu11','-fblocks',sanitizer,'-g',c,'-o',tmp/'primitives'])
    run([tmp/'primitives','baseline' if args.baseline else 'modified'])
    if not args.baseline:
        backend=(source/'Application/ESPOverlay/ESP/Kernel/DopamineMemory.mm').read_text()
        state=backend[backend.index('namespace {'):backend.index('void PrepareLogPaths()')]+ '\n}\n'
        functions=backend[backend.index('bool DSMemoryBind('):len(backend)]
        cpp=tmp/'backend.cpp'
        cpp.write_text('#include "DirectMemoryBackendHarness.h"\n'+state+functions+'\n#include "DirectMemoryBackendCases.h"\n')
        run(['clang++','-std=c++20',sanitizer,'-g','-pthread','-I',tests,
             '-I',source/'Application/ESPOverlay/ESP/Kernel',cpp,'-o',tmp/'backend'])
        run([tmp/'backend'])
    run(['clang++','-std=c++20',sanitizer,'-g','-I',source/'Application/ESPOverlay/ESP/Kernel',
         '-I',repo/'Application/Dopamine/UI',tests/'CoreAndRouteTests.cpp','-o',tmp/'core-route'])
    run([tmp/'core-route'])
