#!/usr/bin/env python3
from pathlib import Path
import hashlib,shutil,sys,zipfile
root=Path(__file__).resolve().parents[1]
archive=Path(sys.argv[1]);expected='a08ffa21611cebf40ffab7dbd8c96e739686517a2888214bd1f01fea0890d0c4'
assert hashlib.sha256(archive.read_bytes()).hexdigest()==expected
include=root/'BaseBin/.include';shutil.copytree(root/'BaseBin/_external/include',include,dirs_exist_ok=True)
if (include/'xpc').exists():shutil.rmtree(include/'xpc')
for dst,src in [('libjailbreak','libjailbreak/src'),('libroothider','libroothider/src'),('choma','ChOma/src'),('xpf','XPF/src')]:
 (include/dst).mkdir(exist_ok=True)
 for p in (root/'BaseBin'/src).glob('*.h'):shutil.copy2(p,include/dst/p.name)
with zipfile.ZipFile(archive) as z:
 for name in z.namelist():
  prefix='Payload/Dopamine.app/'
  if not name.startswith(prefix) or name.endswith('/'):continue
  rel=name[len(prefix):];locations=[]
  if '/' not in rel:
   if rel.endswith('.dylib'):locations=['BaseBin/.build/'+rel]
   elif rel in ['basebin.tar','basebin.tc']:locations=['BaseBin/'+rel]
   elif rel=='libroot.deb':locations=['Packages/libroot/'+rel]
   elif rel=='basebin-link.deb':locations=['Packages/basebin-link/'+rel]
   elif rel=='libkrw-dopamine.deb':locations=['Packages/libkrw-provider/'+rel]
   elif rel.startswith('launchctl_'):locations=['Packages/additional/'+rel,'Application/Dopamine/Resources/'+rel]
   elif rel.endswith(('.tar.zst','.deb','.roothide')) and rel not in ['sileo.deb','zebra.deb','roothideapp.deb']:locations=['Application/Dopamine/Resources/'+rel]
  elif rel.startswith('Frameworks/palera1n.framework/'):
   locations=['Application/RuntimeDependencies/'+rel]
  for dest in locations:
   p=root/dest;p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(z.read(name))
print('ROOT_HIDE DEPENDENCIES PASS: release 3.0.12-29 SHA256 '+expected)
