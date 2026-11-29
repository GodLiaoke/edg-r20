#!/usr/bin/env python3
"""Exercise actual production detail functions plus bounded dump-layout fixtures."""
import argparse
from pathlib import Path
import subprocess
import tempfile

root=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('--baseline',type=Path);args=p.parse_args()
source=((args.baseline or root)/'Application/ESPOverlay/ESP/DrawESP.mm').read_text()
if not args.baseline:
    assert 'SJZ_CSTR(" · ")' in source
    assert 'SJZ_CSTR("头")' in source
    assert 'SJZ_CSTR("甲")' in source
    assert "Â·" not in source and "å¤´" not in source and "ç²" not in source
def extract(start,end):
    a=source.index(start);return source[a:source.index(end,a)]
hero_boundary=('static const char *JuesheHeroNameFromCode('
               if 'static const char *JuesheHeroNameFromCode(' in source
               else 'static std::string JuesheReadHeroName(')
armor_boundary=('static dfmdetails::Armor JuesheReadDefense('
                if 'static dfmdetails::Armor JuesheReadDefense(' in source
                else 'static bool JuesheReadHeadArmor(')
parts=[
    extract('static inline void JuesheAppendUtf8(', 'static bool JuesheBuildActorBox('),
    extract(armor_boundary, hero_boundary),
    extract('static const char *JuesheWeaponNameFromCode(', 'static void JuesheDrawBox('),
    extract('static void JuesheDrawInfo(', 'struct JueshePlayerCardData'),
]
with tempfile.TemporaryDirectory(prefix='sakura-details-') as path:
    tmp=Path(path);(tmp/'actual-details.inc').write_text('\n'.join(parts));exe=tmp/'details'
    subprocess.run(['clang++','-std=c++17','-Wall','-Wextra','-Wno-unused-function',
        '-fsanitize=address,undefined','-g',*(['-DBASELINE'] if args.baseline else []),
        '-I',str(root/'Application/ESPOverlay/ESP'),'-I',str(tmp),
        str(root/'Tests/DetailReaderCases.cpp'),'-o',str(exe)],check=True)
    subprocess.run([str(exe)],check=True)
