#!/usr/bin/env python3
"""Stage the exact 3.0.12 runtime dependencies, never an upstream application executable."""
from pathlib import Path
import hashlib, os, shutil, subprocess, sys, urllib.request, zipfile
ROOT=Path(__file__).resolve().parents[1]
SHA='aa77b06a6b607c356cdf3416b3062480e21db8bedd2297d0c092aa66a1bc08bc'
archive=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else ROOT/'.cache/Dopamine-3.0.12.ipa'
if not archive.exists():
 archive.parent.mkdir(parents=True,exist_ok=True)
 temporary=archive.with_suffix('.download')
 urllib.request.urlretrieve('https://github.com/opa334/Dopamine/releases/download/3.0.12/Dopamine.ipa',temporary)
 if hashlib.sha256(temporary.read_bytes()).hexdigest()!=SHA: raise SystemExit('Dependency SHA256 mismatch')
 temporary.replace(archive)
assert hashlib.sha256(archive.read_bytes()).hexdigest()==SHA, 'Dependency SHA256 mismatch'
include=ROOT/'BaseBin/.include'
shutil.copytree(ROOT/'BaseBin/_external/include',include,dirs_exist_ok=True)
# Xcode 26 supplies its own XPC headers/module map.
if (include/'xpc').exists(): shutil.rmtree(include/'xpc')
for destination,source in [('libjailbreak','libjailbreak/src'),('choma','ChOma/src'),('xpf','XPF/src')]:
 d=include/destination; d.mkdir(parents=True,exist_ok=True)
 for p in (ROOT/'BaseBin'/source).glob('*.h'): shutil.copy2(p,d/p.name)
with zipfile.ZipFile(archive) as z:
 for name in ['libjailbreak.dylib','libchoma.dylib','libxpf.dylib','basebin.tar','basebin.tc','bootstrap_1800.tar.zst','bootstrap_1900.tar.zst','sileo.deb','zebra.deb','libroot.deb','basebin-link.deb','libkrw-dopamine.deb','launchctl_1_1.2.0_iphoneos-arm64.deb']:
  data=z.read('Payload/Dopamine.app/'+name)
  if name.endswith('.dylib'): locations=['BaseBin/.build/'+name]
  elif name.startswith('basebin.') and not name.endswith('.deb'): locations=['BaseBin/'+name]
  elif name=='libroot.deb': locations=['Packages/libroot/'+name]
  elif name=='basebin-link.deb': locations=['Packages/basebin-link/'+name]
  elif name=='libkrw-dopamine.deb': locations=['Packages/libkrw-provider/'+name]
  elif name.startswith('launchctl_'): locations=['Packages/additional/'+name]
  else: locations=['Application/Dopamine/Resources/'+name]
  if name=='libjailbreak.dylib': locations+=['BaseBin/libjailbreak/'+name]
  for location in locations:
   p=ROOT/location; p.parent.mkdir(parents=True,exist_ok=True); p.write_bytes(data)
print('DEPENDENCIES PASS: Dopamine 3.0.12 SHA256 '+SHA)
if os.environ.get('R20_SKIP_MEMORY_RUNTIME') == '1':
 print('RUNTIME SKIP: R20_SKIP_MEMORY_RUNTIME=1 (the Linux cross build compiles BaseBin/libjailbreak itself)')
else:
 subprocess.run([sys.executable, str(ROOT/'Tools/build_memory_runtime.py')], check=True)
