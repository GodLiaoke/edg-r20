#!/usr/bin/env python3
"""Audit generated bindings and their consumers against an authoritative dump."""
from pathlib import Path
import argparse, json, re
from import_uedump import generate
ROOT=Path(__file__).resolve().parents[1]
def header_values(path):
    text=path.read_text()
    return {m[1]+'::'+name:int(value,0)
      for m in re.finditer(r'namespace (\w+)\s*\{([^{}]*)\}',text,re.S)
      for name,value in re.findall(r'constexpr\s+\w+\s+(\w+)\s*=\s*(0x[\da-fA-F]+|\d+)',m[2])}
p=argparse.ArgumentParser();p.add_argument('source',type=Path);p.add_argument('--baseline',type=Path);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
bindings=json.loads((ROOT/'Config/DeltaForceDumpBindings.json').read_text())
header,manifest=generate(a.source,bindings)
assert header==(ROOT/'Application/ESPOverlay/ESP/DeltaForceOffsets.h').read_text(), 'Header differs from source'
refs={k:[] for k in bindings};unknown=[];raw=[]
for f in (ROOT/'Application/ESPOverlay').rglob('*'):
    if f.suffix not in ['.h','.hpp','.cpp','.mm','.m','.c']:continue
    if f.name=='DeltaForceOffsets.h':continue
    source=f.read_text(errors='replace')
    # Keep line counts for the location report while removing comments.
    code=re.sub(r'/\*.*?\*/',lambda m:'\n'*m[0].count('\n'),source,flags=re.S)
    code=re.sub(r'//[^\n]*','',code)
    for line_no,line in enumerate(code.splitlines(),1):
        for m in re.finditer(r'DFMOffsets::(\w+::\w+)',line):
            key=m[1];where=f.relative_to(ROOT).as_posix()+':'+str(line_no)
            if key in refs:refs[key].append(where)
            else:unknown.append({'name':key,'location':where})
        if f.name in ['DrawESP.mm','DeltaForceRuntime.h'] and re.search(r'\+\s*0x[\da-fA-F]+',line):
            raw.append({'location':f.relative_to(ROOT).as_posix()+':'+str(line_no),'code':line.strip()})
assert not unknown, unknown
assert not raw, raw
old=header_values(a.baseline/'Application/ESPOverlay/ESP/DeltaForceOffsets.h') if a.baseline else {}
new={r['name']:r['value'] for r in manifest['fields']}
report={'authoritative_source':str(a.source.resolve()),'member_set_sha256':manifest['member_set_sha256'],
 'bindings':[{**r,'locations':refs[r['name']],'old_value':old.get(r['name'])} for r in manifest['fields']],
 'changed_values':[{'name':k,'old':hex(old[k]),'new':hex(v),'locations':refs[k]} for k,v in new.items() if k in old and old[k]!=v],
 'added_bindings':[k for k in new if k not in old],
 'removed_bindings':[{'name':k,'old':hex(v)} for k,v in old.items() if k not in new],
 'unbound_references':unknown,'raw_hex_offset_additions':raw,'unresolved':manifest['unresolved']}
a.output.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(f"AUDIT PASS: {len(bindings)} authoritative bindings; {sum(len(v) for v in refs.values())} references; 0 undefined references; 0 raw hex address offsets")
if a.baseline:print(f"BASELINE DELTA: {len(report['changed_values'])} values changed; {len(report['added_bindings'])} bindings added; {len(report['removed_bindings'])} obsolete bindings removed")
