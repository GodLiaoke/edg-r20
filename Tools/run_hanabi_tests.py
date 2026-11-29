#!/usr/bin/env python3
from pathlib import Path
import re,sys,subprocess,json
root=Path(__file__).resolve().parents[1];esp=root/'Application/ESPOverlay/ESP';h=esp/'HanaBi';out=Path(sys.argv[1]).resolve();out.mkdir(parents=True,exist_ok=True)
header=(esp/'ESPFeatureSettings.h').read_text();fixture=['#include <map>','#include <string>','static std::map<std::string,double> values;','static std::string lastWrite;']
for typ,name in re.findall(r'(bool|int|float|uint32_t) ESPGet(\w+)\(void\);',header):
 if name=='InterfaceOrientation':continue
 fixture.append(f'extern "C" {typ} ESPGet{name}(void){{return ({typ})values["{name}"];}}')
 fixture.append(f'extern "C" void ESPSet{name}({typ} v){{lastWrite="{name}";values[lastWrite]=v;}}')
fixture+=['extern "C" bool ESPGetContainerTypeEnabled(int k){return values["ContainerType"+std::to_string(k)];}', 'extern "C" void ESPSetContainerTypeEnabled(int k,bool v){lastWrite="ContainerType"+std::to_string(k);values[lastWrite]=v;}', 'extern "C" void ESPSetContainerTypeMask(uint64_t v){for(int i=0;i<24;++i)values["ContainerType"+std::to_string(i)]=(v>>i)&1;}']
(out/'fixture.inc').write_text('\n'.join(fixture))
sources=[root/'Tests/HanaBiCases.mm',*h.rglob('*.cpp'),*h.rglob('*.mm'),*[esp/'ImGui'/n for n in ['imgui.cpp','imgui_draw.cpp','imgui_tables.cpp','imgui_widgets.cpp','imgui_impl_metal.mm']]]
cmd=['clang++','-std=gnu++20','-g','-O1','-fobjc-arc','-Wno-deprecated-declarations','-fsanitize=address,undefined','-I',str(h),'-I',str(esp),'-I',str(esp/'ImGui'),'-I',str(root/'Application/ESPOverlay'),'-I',str(out),*[str(s) for s in sources],'-framework','Foundation','-framework','Metal','-framework','MetalKit','-framework','QuartzCore','-framework','CoreGraphics','-framework','ImageIO','-o',str(out/'hanabi-tests')]
subprocess.run(cmd,check=True)
subprocess.run([str(out/'hanabi-tests'),str(root/'Application/ESPOverlay/Resources/HanaBi'),str(out),*(['--metal'] if '--metal' in sys.argv else [])],check=True)
