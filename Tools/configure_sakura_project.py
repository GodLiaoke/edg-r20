#!/usr/bin/env python3
from pathlib import Path
import hashlib,json,re,subprocess
root=Path(__file__).resolve().parents[1]
p=root/'Application/Dopamine.xcodeproj/project.pbxproj'
data=json.loads(subprocess.check_output(['plutil','-convert','json','-o','-',str(p)]))
o=data['objects'];s=p.read_text()
# Unlink old auth sources from the integrated target, leaving the donor files archived.
excluded=set()
for key,val in o.items():
 if val.get('isa')=='PBXBuildFile' and Path(o.get(val.get('fileRef'),{}).get('path','')).name in ('SDAuthClient.mm','SDAuthProtectedCore.c'):
  excluded.add(key)
for key in excluded:
 s=re.sub(r'^\s*'+key+r'(?: /\*[^\n]*\*/)?[,]\n','',s,flags=re.M)
refs=[];builds=[]
for name in ('DOSakuraView.m','DOSakuraResume.m'):
 path='Dopamine/UI/'+name
 if any(v.get('path')==path for v in o.values()): continue
 ref=hashlib.sha256(('sakura-ref:'+path).encode()).hexdigest()[:24].upper()
 build=hashlib.sha256(('sakura-build:'+path).encode()).hexdigest()[:24].upper()
 refs.append(ref);builds.append(build)
 s=s.replace('/* End PBXFileReference section */',f'\t\t{ref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.c.objc; path = "{path}"; sourceTree = SOURCE_ROOT; }};\n/* End PBXFileReference section */')
 s=s.replace('/* End PBXBuildFile section */',f'\t\t{build} /* {name} */ = {{isa = PBXBuildFile; fileRef = {ref}; }};\n/* End PBXBuildFile section */')
for ident,field,items in [('8C7198112ABF0E82003C6658','files',builds),(o[data['rootObject']]['mainGroup'],'children',refs)]:
 if items:
  s,n=re.subn(r'(^\t\t'+ident+r'(?: /\*[^\n]*\*/)? = \{\n.*?'+field+r' = \(\n)',lambda m:m[1]+''.join('\t\t\t\t'+item+',\n' for item in items),s,count=1,flags=re.M|re.S)
  assert n==1
s=s.replace('HEADER_SEARCH_PATHS = (', 'HEADER_SEARCH_PATHS = ("$(SRCROOT)/Dopamine/UI", ')
# Use the custom icon only.
s=re.sub(r'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = \([^;]*;', 'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = ();', s)
s=re.sub(r'ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES;', 'ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = NO;', s)
p.write_text(s)
p=root/'Tools/repair_project_membership.py';s=p.read_text().replace("if not path.startswith('ESPOverlay/'):","if Path(path).name in ('SDAuthClient.mm', 'SDAuthProtectedCore.c'):\n        continue\n    if not path.startswith('ESPOverlay/'):")
s=s.replace('len(sources) == 22','len(sources) == 20').replace('22 sources and 9 resources','20 sources and 9 resources');p.write_text(s)
p=root/'Application/Dopamine/Info.plist';s=p.read_text().replace('<string>Dopamine ESP</string>','<string>樱</string>');p.write_text(s)
p=root/'Application/Dopamine/Base.lproj/LaunchScreen.storyboard';s=p.read_text().replace('<color key="backgroundColor" xcode11CocoaTouchSystemColor="systemBackgroundColor" cocoaTouchSystemColor="whiteColor"/>','<color key="backgroundColor" red="1" green="0.969" blue="0.98" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>');p.write_text(s)
print('PROJECT PASS: Sakura sources linked, legacy auth excluded')
