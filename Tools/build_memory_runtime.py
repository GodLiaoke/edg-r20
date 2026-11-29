#!/usr/bin/env python3
"""Build and stage the patched HUD runtime after staging upstream dependencies."""
from pathlib import Path
import hashlib
import os
import shutil
import subprocess

root = Path(__file__).resolve().parents[1]
ldid = Path(os.environ.get('SAKURA_LDID', str(root.parent / 'Tools/ldid'))).resolve()
if not ldid.is_file():
    raise SystemExit('Set SAKURA_LDID to an installed ldid executable')
subprocess.run(['make', '-C', str(root / 'BaseBin/libjailbreak'), '-B',
                'BUILD_STANDALONE=0', 'libjailbreak.dylib'], check=True)
library = root / 'BaseBin/libjailbreak/libjailbreak.dylib'
subprocess.run([str(ldid), '-Cadhoc', '-S', str(library)], check=True)
shutil.copy2(library, root / 'BaseBin/.build/libjailbreak.dylib')
print('RUNTIME PASS: patched arm64/arm64e library built, signed and staged')
print('SHA256 ' + hashlib.sha256(library.read_bytes()).hexdigest())
