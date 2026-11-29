#!/usr/bin/env python3
from pathlib import Path
import argparse,re,sys
p=argparse.ArgumentParser();p.add_argument('log',type=Path);args=p.parse_args()
text=args.log.read_text(errors='replace')
samples=[]
for match in re.finditer(r'\[render\].*?read_draw_ms=([0-9.]+).*?display_fps=([0-9.]+)',text):
    milliseconds,fps=map(float,match.groups())
    if milliseconds>=30 and fps<=20.1:samples.append((milliseconds,fps))
actors=[int(value) for value in re.findall(r'\[esp\].*?actors=(\d+)',text)]
ids={int(value) for value in re.findall(r'(?:state|fashion)_id=(880000000\d+)',text)}
ok=len(samples)>=3 and max(actors,default=0)>=2900 and {88000000025,88000000029,88000000030,88000000041}<=ids
print(f"R7 LOG {'REPRODUCED' if ok else 'FAIL'}: slow_samples={len(samples)} "
      f"max_actors={max(actors,default=0)} ids={','.join(map(str,sorted(ids)))}")
if samples:print('R7 LITERAL SAMPLE: read_draw_ms=%.3f display_fps=%.1f'%samples[-1])
sys.exit(0 if ok else 1)
