#!/usr/bin/env python3
from pathlib import Path
import json,subprocess,sys
root=Path(__file__).resolve().parents[1]
p=root/'Application/Dopamine.xcodeproj/project.pbxproj'
o=json.loads(subprocess.check_output(['plutil','-convert','json','-o','-',str(p)]))['objects']
target=next(v for v in o.values() if v.get('isa')=='PBXNativeTarget' and v['name']=='Dopamine')
phase=next(o[k] for k in target['buildPhases'] if o[k]['isa']=='PBXSourcesBuildPhase')
paths=[o[o[k]['fileRef']].get('path','') for k in phase['files']]
names={Path(p).name for p in paths}
assert not names.intersection({'SDAuthClient.mm','SDAuthProtectedCore.c','PureTrollDSMemory.mm','DSMemory.mm','DSSession.m'})
for name in ['DOSakuraView.m','DOSakuraResume.m','DopamineMemory.mm','DopamineSession.mm','LauncherViewController.mm','DOMainViewController.m','DONavigationController.m']:
 assert name in names, name
compiled_overlay=[root/'Application'/p for p in paths if p.startswith('ESPOverlay/')]
hanabi_sources={p.relative_to(root/'Application').as_posix() for p in (root/'Application/ESPOverlay/ESP/HanaBi').rglob('*') if p.suffix in {'.cpp','.mm'}}
assert hanabi_sources and hanabi_sources.issubset(set(paths))
assert len(paths)==len(set(paths)), 'duplicate source build membership'
assert '#define IMGUI_VERSION       "1.93.1 WIP"' in (root/'Application/ESPOverlay/ESP/ImGui/imgui.h').read_text()
retired={'HUDFloatingIcon.jpg','BackEnemyIcon.png','TopStatsIcon.png','LootPanelAtlas.png','sileo.deb','zebra.deb','roothideapp.deb','PkgManagers.plist'}
assert not any(Path(v.get('path','')).name in retired for v in o.values())
forbidden=['CoordDecrypt','CoordDriverBridge','coord_decrypt','DSTargetGetGameThreadEnvironment','DSGameThreadEnvironment','unicorn','capstone']
assert not (root/'Application/ESPOverlay/ESP/Decrypt').exists()
for file in [root/'Application/Dopamine.xcodeproj/project.pbxproj', *(root/'Application/ESPOverlay/ESP').rglob('*.h'), *(root/'Application/ESPOverlay/ESP').rglob('*.mm')]:
 text=file.read_text(errors='replace')
 assert not any(token.lower() in text.lower() for token in forbidden), file
for p in compiled_overlay:
 s=p.read_text()
 assert 'SDAuth' not in s, p
for key,v in o.items():
 if v.get('isa')=='PBXSourcesBuildPhase' and v is not phase:
  assert not set(v['files']) & set(phase['files']), key
print('DECRYPT REMOVAL PASS: implementation, interfaces, calls, build references and libraries absent')
print(f'SOURCE PASS: {len(compiled_overlay)} overlay sources; all HanaBi sources linked once; ImGui 1.93.1; no retired HUD resources or compiled card-key gate')
if len(sys.argv)>1:
 app=Path(sys.argv[1]);import plistlib
 info=plistlib.loads((app/'Info.plist').read_bytes());binary=app/info['CFBundleExecutable']
 symbols=subprocess.check_output(['nm',str(binary)],text=True)
 assert 'SDAuth' not in symbols
 assert not any(x.lower() in symbols.lower() for x in forbidden+['_uc_open','_uc_emu_start','_cs_open'])
 dependencies=subprocess.check_output(['otool','-L',str(binary)],text=True)
 assert not any(x.lower() in dependencies.lower() for x in ['coord_decrypt','unicorn','capstone'])
 print('LINK PASS: no coordinate decode/emulator symbols or dependencies')
 for symbol in ['_ESPHUDMain','_DOSakuraPrepareResume','_DOSakuraResumeMain','_DSTargetRead']:
  assert symbol in symbols,symbol
 assert info['CFBundleDisplayName']=='樱'
 assert info['CFBundleName']=='樱'
 assert info['DopamineCoreVersion']=='3.0.12'
 assert (app/'basebin.tar').is_file()
 assert info['SakuraRootHideVersion']=='3.0.12-29'
 for name in ['libjailbreak.dylib','libroothider.dylib','Dopamine.roothide','HanaBi/yae-character.hbc','HanaBi/LXGWWenKai-Medium.subset.ttf']:
  assert (app/name).is_file(),name
 assert not any((app/name).exists() for name in retired)
 print('ROOT_HIDE PASS: 3.0.12-29 runtime and Yae assets present; store and manager installers absent')
 print('BINARY PASS: Sakura UI + HUD + resume entry linked; no SDAuth symbols; core 3.0.12')
