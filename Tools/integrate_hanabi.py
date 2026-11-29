#!/usr/bin/env python3
from pathlib import Path
import json,subprocess,hashlib
root=Path(__file__).resolve().parents[1]
p=root/'Application/ESPOverlay/ESP/HUD/DrawGameView.mm';s=p.read_text()
s=s.replace('#include "HUDWorkerFont.h"','#include "HUDWorkerFont.h"\n#include "HanaBi/ui/shell.h"\n#import "HanaBi/gfx/backdrop.h"\nstatic std::unique_ptr<hb::Shell> gHanaBiMenu;\nstatic ImFont *gHanaBiFont = nullptr;\nstatic ImFont *gHanaBiDisplayFont = nullptr;')
# unique_ptr must be available before its first use.
s=s.replace('#include "HanaBi/ui/shell.h"','#include <memory>\n#include "HanaBi/ui/shell.h"')
a=s.index('struct HUDFeatureItem');b=s.index('static void HUDClampFloatingBall',a)
s=s[:a]+'''static void HUDDrawCenteredMenu(const ImVec2 &displaySize, ImTextureID backdrop) {
    if (!gHUDMenuOpen || !gHanaBiMenu) return;
    const float scale = std::max(0.1f, std::min(displaySize.x * .92f / 1050.f, displaySize.y * .90f / 680.f));
    gHUDMenuSize = ImVec2(1050.f * scale, 680.f * scale);
    if (!gHUDMenuPositionInitialized || displaySize.x != gHUDMenuLastDisplaySize.x || displaySize.y != gHUDMenuLastDisplaySize.y) {
        gHUDMenuPosition = ImVec2((displaySize.x-gHUDMenuSize.x)*.5f,(displaySize.y-gHUDMenuSize.y)*.5f);
        gHUDMenuPositionInitialized = true;
        gHUDMenuLastDisplaySize = displaySize;
        gHanaBiMenu->ResetInput();
    }
    ImGui::SetNextWindowPos(gHUDMenuPosition, ImGuiCond_Always);
    ImGui::SetNextWindowSize(gHUDMenuSize, ImGuiCond_Always);
    ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(0,0));
    const auto flags=ImGuiWindowFlags_NoDecoration|ImGuiWindowFlags_NoMove|ImGuiWindowFlags_NoResize|ImGuiWindowFlags_NoSavedSettings|ImGuiWindowFlags_NoBackground|ImGuiWindowFlags_NoScrollbar|ImGuiWindowFlags_NoScrollWithMouse;
    if (ImGui::Begin("##sakura-hanabi", nullptr, flags)) {
        ImGui::SetCursorScreenPos(ImVec2(gHUDMenuPosition.x+180.f*scale,gHUDMenuPosition.y));
        ImGui::InvisibleButton("##hanabi-drag",ImVec2(gHUDMenuSize.x-254.f*scale,64.f*scale));
        if(ImGui::IsItemActive()&&ImGui::IsMouseDragging(0,6.f)) {
            const ImVec2 d=ImGui::GetIO().MouseDelta;
            gHUDMenuPosition.x=std::clamp(gHUDMenuPosition.x+d.x,0.f,std::max(0.f,displaySize.x-gHUDMenuSize.x));
            gHUDMenuPosition.y=std::clamp(gHUDMenuPosition.y+d.y,0.f,std::max(0.f,displaySize.y-gHUDMenuSize.y));
        }
        gHanaBiMenu->Layout(displaySize,gHUDMenuPosition,gHUDMenuSize);
        gHanaBiMenu->backdrop=backdrop;
        gHanaBiMenu->ApplyFonts(gHanaBiFont ?: ImGui::GetFont(),gHanaBiDisplayFont);
        gHanaBiMenu->Draw(ImGui::GetWindowDrawList(),ImGui::GetIO().DeltaTime);
        if(gHanaBiMenu->closed)gHUDMenuOpen=false;
    }
    ImGui::End();ImGui::PopStyleVar();
}

'''+s[b:]
s=s.replace('@property (nonatomic, strong) AVAudioPlayer *deathSoundPlayer;','@property (nonatomic, strong) AVAudioPlayer *deathSoundPlayer;\n@property (nonatomic, strong) HBBackdrop *hanaBiBackdrop;')
needle='    ImGui::StyleColorsDark();\n    HUDApplyImGuiStyle();'
replacement='''    NSString *assetDirectory = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"HanaBi"];
    NSString *menuFontPath = [assetDirectory stringByAppendingPathComponent:@"LXGWWenKai-Medium.subset.ttf"];
    ImFontConfig menuConfig; menuConfig.SizePixels=30.f; menuConfig.OversampleH=menuConfig.OversampleV=1;
    gHanaBiFont=io.Fonts->AddFontFromFileTTF(menuFontPath.fileSystemRepresentation,30.f,&menuConfig);
    if(gHanaBiFont) {
        // The original subset lacks some game/container labels. Merge the complete
        // existing Chinese font into this UI-only atlas, leaving the worker alone.
        ImFontConfig fallback=hudfont::Config();fallback.MergeMode=true;
        io.Fonts->AddFontFromMemoryTTF((void*)ImFont_data,ImFont_data_size,30.f,&fallback,glyphRanges);
    }
    NSString *displayFontPath=[assetDirectory stringByAppendingPathComponent:@"CormorantGaramond.subset.ttf"];
    gHanaBiDisplayFont=io.Fonts->AddFontFromFileTTF(displayFontPath.fileSystemRepresentation,30.f,&menuConfig);
    gHanaBiMenu=std::make_unique<hb::Shell>();
    NSError *backgroundError=nil;
    self.hanaBiBackdrop=[[HBBackdrop alloc]initWithDevice:self.device directory:assetDirectory error:&backgroundError];
    if(backgroundError)DSDiagnosticsLog("HanaBi","background error: %s",backgroundError.localizedDescription.UTF8String);
    ImGui::StyleColorsDark();
    HUDApplyImGuiStyle();
    ImGuiStyle &skin=ImGui::GetStyle();skin.Colors[ImGuiCol_PopupBg]=ImVec4(.17f,.08f,.19f,.99f);
    skin.Colors[ImGuiCol_Text]=ImVec4(1.f,.94f,.98f,1.f);
    skin.Colors[ImGuiCol_FrameBg]=ImVec4(.29f,.15f,.31f,1.f);
    skin.Colors[ImGuiCol_CheckMark]=ImVec4(.95f,.72f,.87f,1.f);'''
assert needle in s;s=s.replace(needle,replacement)
s=s.replace('    HUDDrawCenteredMenu(io.DisplaySize, backEnemyIconTexture);','''    if(gHUDMenuOpen) {
        const float scale=std::max(.1f,std::min(io.DisplaySize.x*.92f/1050.f,io.DisplaySize.y*.90f/680.f));
        [self.hanaBiBackdrop encode:commandBuffer width:(NSUInteger)(1050.f*scale) height:(NSUInteger)(680.f*scale) time:CACurrentMediaTime()];
    } else if(gHanaBiMenu) gHanaBiMenu->ResetInput();
    HUDDrawCenteredMenu(io.DisplaySize,(ImTextureID)(__bridge void*)self.hanaBiBackdrop.texture);''')
s=s.replace('        ImGui_ImplMetal_Shutdown();','        gHanaBiMenu.reset();gHanaBiFont=nullptr;gHanaBiDisplayFont=nullptr;\n        ImGui_ImplMetal_Shutdown();')
p.write_text(s)
# Add all source files and the resource directory once, plus RootHide release extras.
p=root/'Application/Dopamine.xcodeproj/project.pbxproj';x=json.loads(subprocess.check_output(['plutil','-convert','json','-o','-',str(p)]));o=x['objects'];t=next(v for v in o.values() if v.get('isa')=='PBXNativeTarget' and v['name']=='Dopamine');main=o[o[x['rootObject']]['mainGroup']]
def add(path,kind,typ):
 ref=hashlib.sha256(('hanabi-ref:'+path).encode()).hexdigest()[:24].upper();b=hashlib.sha256(('hanabi-build:'+path).encode()).hexdigest()[:24].upper()
 o[ref]={'isa':'PBXFileReference','lastKnownFileType':typ,'path':path,'sourceTree':'SOURCE_ROOT'};o[b]={'isa':'PBXBuildFile','fileRef':ref}
 phase=next(o[k] for k in t['buildPhases'] if o[k]['isa']==kind)
 if b not in phase['files']:phase['files'].append(b)
 if ref not in main['children']:main['children'].append(ref)
for source in sorted((root/'Application/ESPOverlay/ESP/HanaBi').rglob('*')):
 if source.suffix in ['.cpp','.mm']:add(source.relative_to(root/'Application').as_posix(),'PBXSourcesBuildPhase','sourcecode.cpp.objcpp' if source.suffix=='.mm' else 'sourcecode.cpp.cpp')
add('ESPOverlay/Resources/HanaBi','PBXResourcesBuildPhase','folder')
for name in ['roothideapp.deb','Dopamine.roothide','launchctl_1_1.2.0_iphoneos-arm64e.deb']:add('Dopamine/Resources/'+name,'PBXResourcesBuildPhase','file')
add('../BaseBin/.build/libroothider.dylib','PBXFrameworksBuildPhase','compiled.mach-o.dylib')
add('../BaseBin/.build/libroothider.dylib','PBXResourcesBuildPhase','compiled.mach-o.dylib')
# RootHide builds this auxiliary exploit separately; package the pinned release dependency.
add('RuntimeDependencies/Frameworks/palera1n.framework','PBXResourcesBuildPhase','wrapper.framework')
def emit(v,level=0):
 pad='\t'*level
 if isinstance(v,dict):return '{\n'+''.join(pad+'\t'+json.dumps(k)+' = '+emit(a,level+1)+';\n' for k,a in v.items())+pad+'}'
 if isinstance(v,list):return '(\n'+''.join(pad+'\t'+emit(a,level+1)+',\n' for a in v)+pad+')'
 return json.dumps(v,ensure_ascii=False) if isinstance(v,str) else str(v)
p.write_text('// !$*UTF8*$!\n'+emit(x)+'\n')
print('HUD INTEGRATION PASS: original menu removed; HanaBi sources and RootHide resources linked')
