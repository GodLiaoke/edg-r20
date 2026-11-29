from pathlib import Path
import subprocess,json,re,hashlib,sys
root=Path(__file__).resolve().parents[1]
project=root/'Application/Dopamine.xcodeproj/project.pbxproj'
donor=Path(sys.argv[1])
def parse(p): return json.loads(subprocess.check_output(['plutil','-convert','json','-o','-',str(p)]))
x=parse(project); objects=x['objects']; d=parse(donor)['objects']; text=project.read_text()
target=next(v for v in objects.values() if v['isa']=='PBXNativeTarget' and v['name']=='Dopamine')
phases={objects[k]['isa']:k for k in target['buildPhases'] if 'files' in objects[k]}
# PBXCopyFilesBuildPhase is not changed here; existing Dopamine runtime embedding stays intact.
additions={'PBXBuildFile':[],'PBXFileReference':[]}; items={k:[] for k in ['PBXSourcesBuildPhase','PBXFrameworksBuildPhase','PBXResourcesBuildPhase']}; refs=[]
def uid(s): return hashlib.sha256(s.encode()).hexdigest()[:24].upper()
def quote(s): return json.dumps(s,ensure_ascii=False)
def add(path,kind,source='SOURCE_ROOT',filetype=None):
 ref=uid('ESP-reference:'+path); build=uid('ESP-build:'+path); name=Path(path).name
 if not filetype:
  filetype={'.mm':'sourcecode.cpp.objcpp','.m':'sourcecode.c.objc','.c':'sourcecode.c.c','.cpp':'sourcecode.cpp.cpp','.framework':'wrapper.framework','.tbd':'sourcecode.text-based-dylib-definition','.png':'image.png','.jpg':'image.jpeg','.mp3':'audio.mp3'}.get(Path(path).suffix,'file')
 additions['PBXFileReference'].append(f'\t\t{ref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {quote(filetype)}; path = {quote(path)}; sourceTree = {quote(source)}; }};')
 additions['PBXBuildFile'].append(f'\t\t{build} /* {name} */ = {{isa = PBXBuildFile; fileRef = {ref}; }};')
 items[kind].append(build); refs.append(ref)
for phase in d.values():
 if phase['isa']=='PBXSourcesBuildPhase':
  for b in phase['files']:
   path=d[d[b]['fileRef']]['path']; relative=path.removeprefix('ESPOnlyPureTrollLive/')
   if relative.startswith(('Exploitation/','patchfinder/')) or relative=='Sources/LauncherAppDelegate.m' or relative.startswith(('ESP/Kernel/','ESP/Decrypt/')): continue
   add('ESPOverlay/'+relative,'PBXSourcesBuildPhase')
for name in ['DopamineMemory.mm','DopamineSession.mm']: add('ESPOverlay/ESP/Kernel/'+name,'PBXSourcesBuildPhase')
for name in ['Metal','MetalKit','QuartzCore','AVFoundation','Security']: add('System/Library/Frameworks/'+name+'.framework','PBXFrameworksBuildPhase','SDKROOT')
add('usr/lib/libproc.tbd','PBXFrameworksBuildPhase','SDKROOT')
for name in ['BackBoardServices','FrontBoardServices','GraphicsServices','SpringBoardServices']: add('ESPOverlay/libraries/'+name+'.tbd','PBXFrameworksBuildPhase')
for p in sorted((root/'Application/ESPOverlay/Resources').iterdir()):
 if p.is_file(): add('ESPOverlay/Resources/'+p.name,'PBXResourcesBuildPhase')
for section,lines in additions.items(): text=text.replace('/* End '+section+' section */','\n'.join(lines)+'\n/* End '+section+' section */')
for kind,ids in items.items():
 phase=phases[kind]
 pattern=r'(^\t\t'+phase+r' /\*[^\n]*\*/ = \{\n.*?files = \(\n)'
 text,n=re.subn(pattern,lambda m:m[1]+''.join('\t\t\t\t'+v+',\n' for v in ids),text,count=1,flags=re.M|re.S); assert n==1,kind
# Add browsable file references to the main group (without moving donor headers).
main=objects[x['rootObject']]['mainGroup']
text,n=re.subn(r'(\t\t'+main+r'[^\n]*= \{.*?children = \(\n)',lambda m:m[1]+''.join('\t\t\t\t'+v+',\n' for v in refs),text,count=1,flags=re.S); assert n==1
headers=['$(inherited)','$(SRCROOT)/../BaseBin/.include']+[f'$(SRCROOT)/ESPOverlay/{p}' for p in ['', 'Sources','Protection','ESP','ESP/HUD','ESP/Headers','ESP/ImGui','External/include']]
for configid in objects[target['buildConfigurationList']]['buildConfigurations']:
 pattern=r'(\t\t'+configid+r' /\*.*?\*/ = \{.*?buildSettings = \{)(.*?)(\n\t\t\t\};)'
 def patch(m):
  body=m[2]
  for k,v in {'PRODUCT_BUNDLE_IDENTIFIER':'com.cb.esponly.puretroll.live','MARKETING_VERSION':'3.2.2','CURRENT_PROJECT_VERSION':'322'}.items(): body=re.sub(r'\b'+k+r' = [^;]+;',k+' = '+quote(v)+';',body)
  body+='\n\t\t\t\tEXECUTABLE_NAME = ESPOnlyPureTrollLive;\n\t\t\t\tHEADER_SEARCH_PATHS = ('+', '.join(map(quote,headers))+');\n\t\t\t\tOTHER_LDFLAGS = ("$(inherited)", "-lc++", "-lz");\n\t\t\t\tCODE_SIGN_ENTITLEMENTS = Dopamine/Dopamine.entitlements;'
  return m[1]+body+m[3]
 text,n=re.subn(pattern,patch,text,count=1,flags=re.S); assert n==1
project.write_text(text)
print('PROJECT PASS: added',len(items['PBXSourcesBuildPhase']),'overlay source files;',len(items['PBXResourcesBuildPhase']),'resources')
