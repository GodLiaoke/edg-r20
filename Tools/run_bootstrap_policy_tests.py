#!/usr/bin/env python3
from pathlib import Path
import subprocess,tempfile,tarfile,zstandard
root=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='sakura-bootstrap-policy-') as tmp:
 exe=Path(tmp)/'policy'
 subprocess.run(['clang','-fobjc-arc','-fblocks','-fsanitize=address,undefined','-g',
  '-I',str(root/'Application/Dopamine/Jailbreak'),str(root/'Tests/BootstrapPolicyCases.m'),
  '-framework','Foundation','-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
for archive in sorted((root/'Application/Dopamine/Resources').glob('bootstrap_*.tar.zst')):
 with archive.open('rb') as source,zstandard.ZstdDecompressor().stream_reader(source) as stream,tarfile.open(fileobj=stream,mode='r|') as tar:
  scripts=[tar.extractfile(item).read().decode() for item in tar if item.name.removeprefix('./')=='prep_bootstrap.sh']
  assert len(scripts)==1
  script=scripts[0]
  assert 'if [ -z "$NO_PASSWORD_PROMPT" ]; then' in script
  assert script.index('if [ -z "$NO_PASSWORD_PROMPT" ]; then')<script.index('"Set Password"')<script.index('\nfi')
  print('BOOTSTRAP CONTRACT PASS:',archive.name,'supports NO_PASSWORD_PROMPT')
